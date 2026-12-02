#!/bin/sh

mkdir -p /run/conf
cp /etc/dnscrypt-proxy/dnscrypt-proxy.toml /run/conf

for _ARG in "$@"; do
  case "$_ARG" in
    --*) ARG="${_ARG#--}" ;;
    -*)  ARG="${_ARG#-}" ;;
    *)   ARG="$_ARG" ;;
  esac

  case "$ARG" in
    server=*)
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
      mawk -v doh="${ARG#*=}" \
           '/server_names =/{print "server_names = [\x27" doh "\x27]";next}
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;
    loglevel=*)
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
      mawk '/^cache[[:space:]]*=/{print "cache = false";next}
            /^cache_size[[:space:]]*=/{print "cache_size = 0";next}
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;
    cachesize=*)
      mawk -v size="${ARG#*=}" \
           '/^cache_size[[:space:]]*=/{ $0 = "cache_size = " size }
            {print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;
    anonymized)
      mawk '/^\[sources\]/{print "[anonymized_dns]";print "routes = [";print "  { server_name='\''*'\'', via=['\''anon-relay-ams'\'', '\''anon-relay-par'\'', '\''anon-cs-md'\'', '\''anon-cs-fi'\'', '\''anon-cs-nl'\'', '\''anon-cs-pt'\'', '\''anon-ibksturm'\'', '\''anon-kama'\''] }";print "]\n";print "[sources]";next}{ print }' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;
    doh-route=*)
      mawk -v route="${ARG#*=}" '{sub(/server_name='\''[^'\'']+'\''/, "server_name='\''" route "'\''");print}' /run/conf/dnscrypt-proxy.toml >/run/conf/.tmp && mv /run/conf/.tmp /run/conf/dnscrypt-proxy.toml
      ;;
  esac
done

touch /run/conf/forwarding-rules.txt

[ "${LEVEL:-2}" -gt 6 ] && exec >/dev/null 2>&1
exec dnscrypt-proxy -config /run/conf/dnscrypt-proxy.toml
