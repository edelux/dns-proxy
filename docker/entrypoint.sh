#!/bin/sh

# Initialize runtime configuration.
mkdir -p /run/conf
:>/run/conf/forwarding-rules.txt
cp /etc/dnscrypt-proxy/dnscrypt-proxy.toml /run/conf

# Parse command-line arguments.
for _ARG in "$@"; do
  case "$_ARG" in
    --*) ARG="${_ARG#--}" ;;
    -*)  ARG="${_ARG#-}" ;;
    *)   ARG="$_ARG" ;;
  esac

  case "$ARG" in

    server=*)
      # Validate and append split DNS forwarding rules.
      RULE=$(mawk -F/ -v rule="${ARG#*=}" 'BEGIN {
        if (split(rule, fields, "/") != 3 ||
          fields[1] != "" ||
          fields[2] == "" ||
          fields[3] == "") exit 1
        print fields[2], fields[3]
      }') || { printf "Invalid forwarding rule: %s\n" "${ARG#*=}" >&2; exit 1; }

      printf "%s\n" "$RULE" >>/run/conf/forwarding-rules.txt
      ;;

    doh-server=*)
      # Override the upstream resolver.
      mawk -v doh="${ARG#*=}" \
           '/server_names =/{print "server_names = [\x27" doh "\x27]";next}
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;

    loglevel=*)
      # Normalize and validate the logging level.
      LEVEL=$(mawk -v level="${ARG#*=}" 'BEGIN {
        level = toupper(level)
        if      (level == "DEBUG")    print 0
        else if (level == "INFO")     print 1
        else if (level == "NOTICE")   print 2
        else if (level == "WARNING")  print 3
        else if (level == "ERROR")    print 4
        else if (level == "CRITICAL") print 5
        else if (level == "FATAL")    print 6
        else if (level == "QUIET")    print 7
        else if (level ~ /^[0-9]+$/)  print (level > 6 ? 7 : level + 0)
        else exit 1
      }') || { printf "Invalid log level: %s\n" "${ARG#*=}" >&2; exit 1; }

      mawk -v level="$LEVEL" \
           '/^log_level[[:space:]]*=/{ $0 = "log_level = " level }
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;

    nocache)
      # Disable DNS caching.
      mawk '/^cache[[:space:]]*=/{print "cache = false";next}
            /^cache_size[[:space:]]*=/{print "cache_size = 0";next}
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;

    cachesize=*)
      # Set DNS cache capacity.
      mawk -v size="${ARG#*=}" \
           '/^cache_size[[:space:]]*=/{ $0 = "cache_size = " size }
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;

    anonymized)
      # Enable Anonymized DNSCrypt and disable DoH/ODoH.
      mawk -v relays="${RELAYS:-}" \
           '/^server_names[[:space:]]*=/ {$0 = "server_names = [\x27cs-fl\x27, \x27cs-ga\x27, \x27cs-nyc\x27, \x27dnscrypt.ca-ipv4\x27, \x27scaleway-fr\x27, \x27cs-pt\x27, \x27cs-nl\x27, \x27cs-london\x27]"}
            /^dnscrypt_servers[[:space:]]*=/ {$0 = "dnscrypt_servers = true"}
            /^doh_servers[[:space:]]*=/ {$0 = "doh_servers = false"}
            /^odoh_servers[[:space:]]*=/ {$0 = "odoh_servers = false"}

            /^\[sources\]$/ {
            if (relays == "")
              relays = "\x27anon-relay-ams\x27, \x27anon-relay-par\x27, \x27anon-cs-md\x27, \x27anon-cs-fi\x27, \x27anon-cs-nl\x27, \x27anon-cs-pt\x27, \x27anon-ibksturm\x27, \x27anon-kama\x27"

            print "[anonymized_dns]"
            print "skip_incompatible = true"
            print "direct_cert_fallback = false"
            print "routes = ["
            print "  { server_name=\x27*\x27, via=[" relays "] }"
            print "]\n"}
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;

    relay=*)
      # Validate and override the relay list.
      RELAYS=$(mawk -v relays="${ARG#*=}" 'BEGIN {
        n = split(relays, fields, ",")
        if (n == 0) exit 1

        for (i = 1; i <= n; i++) {
          if (fields[i] !~ /^[a-zA-Z0-9_-]+$/) exit 1
          printf "%s\x27%s\x27", (i > 1 ? ", " : ""), fields[i]
        }
      }') || { printf "Invalid relay list: %s\n" "${ARG#*=}" >&2; exit 1; }

      mawk -v relays="$RELAYS" \
        '/server_name=/ {sub(/via=\[[^]]*\]/, "via=[" relays "]")}
         {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;

    *)
      # Reject unsupported arguments.
        printf "Unknown parameter: %s\n" "$_ARG" >&2
        exit 1
      ;;

  esac
done

# Suppress stdout and stderr in quiet mode.
[ "${LEVEL:-2}" -gt 6 ] && exec >/dev/null 2>&1

# Run DNSCrypt Proxy as the main container process.
exec dnscrypt-proxy -config /run/conf/dnscrypt-proxy.toml
