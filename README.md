# dns-proxy
A secure, minimal DNS resolver container with DNS-over-HTTPS (DoH), DNSCrypt v2, Anonymized DNSCrypt, caching, split DNS, DNS cloaking, and DNS filtering — ideal for cloud and local infrastructure.

## 🐧 About
`edelux/dns-proxy` is a lightweight container built from [Debian Stable](https://www.debian.org/releases/stable/) and designed for secure, low-footprint DNS resolution.

This project began as a practical solution for securing DNS resolution on my own Linux laptop.  I wanted to reduce how much of my internet activity could be inferred from DNS queries by my Internet Service Provider (ISP) and the DNS resolver operator — often the same organization. Although most of my connections already use encrypted protocols such as TLS (the successor to SSL), SSH, and other secure transports, traditional DNS queries are typically transmitted without encryption. That makes domain lookups observable and potentially loggable, even when the application traffic itself is encrypted.

Encrypting DNS protects DNS queries in transit to the selected resolver, but **does not make internet browsing anonymous**. ISPs may still observe destination IP addresses, traffic patterns, and other metadata. The DNS resolver itself may also see queries, depending on the protocol and anonymization configuration. Anonymized DNSCrypt can separate the client IP address from the DNS query as seen by the upstream resolver when correctly configured with compatible relays; it is not the same thing as ordinary DoH.

Over time, this personal project evolved into a reusable DNS service that I also incorporate into the IT infrastructure of organizations I advise as a Platform Engineer and Information Security Specialist. I hope you find it useful, whether for personal use or as part of your IT infrastructure!  ;-)

This image uses [`dnscrypt-proxy`](https://github.com/DNSCrypt/dnscrypt-proxy) as its sole DNS service to provide:

* **DNS-over-HTTPS (DoH)** and **DNSCrypt v2** encrypted upstreams by default.
* **Anonymized DNSCrypt** with configurable relays and a dedicated resolver list.
* **Native DNS caching and split DNS**.
* **DNS cloaking** with custom hostname mappings, configurable TTL, and optional reverse DNS resolution.
* **DNS filtering** with configurable domain blocklists and allowlists for local DNS policy enforcement.
* **Unprivileged DNS service** running as nobody after initialization.
* **Minimal scratch runtime** built from selected Debian packages extracted with `dpkg -x`.
* **Package inventory** in `/var/lib/dpkg/list.txt` and `/var/lib/dpkg/status`, including `ca-certificates` for update tracking and vulnerability assessment.

## 🚀 Quick Start
For a local workstation, bind the published DNS port to the host loopback interface only:

```zsh
docker run --restart always --name dns-proxy \
 -p 127.0.0.1:53:5300/udp \
 -p 127.0.0.1:53:5300/tcp \
 -d edelux/dns-proxy
```

For infrastructure deployments, the DNS proxy can be exposed to other systems and configured with split DNS and anonymized upstream resolution:

```zsh
docker run --restart always --name dns-proxy \
 -p 53:5300/udp -p 53:5300/tcp \
 -d edelux/dns-proxy \
 --server=/amazonaws.com/10.18.0.2 \
 --server=/ec2.internal/10.18.0.2 \
 --anonymized
```

This configuration enables:
* Anonymized DNSCrypt for compatible public resolvers, with DoH and ODoH disabled in this mode
* Split DNS resolution for AWS, for example, internal domains via traditional DNS, as required by the cloud network

**Exposure warning:**  Publishing port 53 over TCP and UDP without specifying a host IP address exposes the DNS service on all host interfaces by default. Use this configuration only when network access is deliberately controlled through firewalls, cloud security groups, or equivalent network security controls. Avoid operating an unrestricted public DNS resolver.

## 🐳 Docker Compose
For a reproducible deployment with additional security controls and optimized resource usage, use the provided docker/compose.yaml configuration:

```zsh
docker compose -f docker/compose.yaml up -d
```

The Docker Compose configuration provides:
* **Read-only root filesystem** to minimize runtime modifications.
* **Linux capability restrictions** following the principle of least privilege.
* **Privilege escalation prevention** through no-new-privileges.
* **Resource limits** for CPU, memory, swap, and process/thread usage.
* **Temporary filesystems** with explicit size limits.
* **JSON log rotation** to control disk usage.
* **Dedicated Docker bridge network** named dns-proxy.
* **Local-only DNS exposure** over TCP and UDP on port 53.
* **Automatic container restart** to improve service availability.

Monitor resource usage:
```zsh
docker stats dns-proxy
```

Inspect container logs:
```zsh
docker logs --tail 50 dns-proxy
```

Verify DNS resolution over UDP and TCP:
```zsh
dig @127.0.0.1 x.org
dig @127.0.0.1 x.org +tcp
```

The Compose profile sets `GOMAXPROCS=1`, `GOMEMLIMIT=40MiB` (a soft Go runtime memory target), CPU quota of 0.05 cores, 48 MiB memory and memory-plus-swap limits, 24 MiB memory reservation, and a PID limit of 24. JSON logs rotate at 5 MB with three files. The resolver catalog cache and log directories use tmpfs; catalog data is not persistent across container stops. The Compose command enables anonymization, a 1024-entry DNS cache, and example private forwarding rules. Adjust these rules to your network.

The provided configuration is intended as a lightweight, hardened deployment for local workstations. Resource limits, network exposure, and split-DNS settings can be adjusted to meet infrastructure requirements.

## 💻 Configure Your Operating System to Use the Local DNS Proxy
### Why configure the system DNS resolver?
Running the container does not automatically cause the operating system or applications to use it. The host's DNS configuration must point to the locally published resolver, so that ordinary system DNS queries are sent to `127.0.0.1:53` and delivered directly to `dnscrypt-proxy` on container port 5300 for encrypted upstream resolution (except domains explicitly configured for split DNS).

The loopback address is local to **each machine**: configuring `127.0.0.1` on another device will not make that device use the resolver running on your laptop. Start the container and verify its published port before switching system DNS, or name resolution may fail.

### Linux: `/etc/resolv.conf`
On systems where `/etc/resolv.conf` is managed directly, configure:

```conf
nameserver 127.0.0.1
```

For example, edit with `sudoedit /etc/resolv.conf`. **First check whether it is generated or symlinked** (`ls -l /etc/resolv.conf`); on many distributions, NetworkManager, `systemd-resolved`, or `resolvconf` owns this file and manual changes will be overwritten. Use the managing service's configuration instead. Avoid adding an external fallback resolver if your goal is to ensure that all ordinary system DNS queries use the local proxy.

### Debian and derivatives using `resolvconf`
If your system **actually uses the `resolvconf` package** to generate `/etc/resolv.conf`, edit:

```text
/etc/resolvconf/resolv.conf.d/base
```

Add:
```conf
nameserver 127.0.0.1
```

Then regenerate the file:
```zsh
sudo resolvconf -u
cat /etc/resolv.conf
```

Check the generated result: other DNS entries may be injected by DHCP, VPNs, or other `resolvconf` fragments. This method does not apply to every Debian/Ubuntu installation; many use `systemd-resolved` or NetworkManager instead.

### Linux with NetworkManager (including many RHEL-family systems)
Use the graphical **Network Settings → active connection → IPv4/IPv6 → DNS** controls to set the IPv4 DNS server to `127.0.0.1` and disable automatic IPv4/IPv6 DNS for that connection, where appropriate. Reconnect and verify the active resolver. For a command-line setup, inspect your active profile with `nmcli connection show --active` and configure its `ipv4.dns`, `ipv4.ignore-auto-dns`, and corresponding IPv6 settings as required.

On RHEL, Fedora, Rocky Linux, AlmaLinux, and other NetworkManager-managed systems, prefer changing the active connection profile rather than editing generated `/etc/resolv.conf` directly.

```zsh
nmcli connection show --active
```

```zsh
sudo nmcli connection modify "CONNECTION_NAME" \
  ipv4.dns "127.0.0.1" \
  ipv4.ignore-auto-dns yes \
  ipv6.ignore-auto-dns yes \
  ipv6.dns ""
```

```zsh
sudo nmcli connection up "CONNECTION_NAME"
```

### Linux with `systemd-resolved`
Configure DNS through `systemd-resolved` or its network manager rather than overwriting a managed symlink. For example, a system-wide drop-in can be created at `/etc/systemd/resolved.conf.d/dns-proxy.conf`:

```ini
[Resolve]
DNS=127.0.0.1
FallbackDNS=
```

Restart the service (`sudo systemctl restart systemd-resolved`) and inspect `resolvectl status`. Be aware that per-link DNS from DHCP/VPN and routing domains can override or supplement global settings; review these before assuming all DNS uses the proxy. A system stub address such as `127.0.0.53` in `/etc/resolv.conf` is normal when `systemd-resolved` is active and does not necessarily mean the proxy is unused.

### macOS
On macOS, open **System Settings → Network → your active connection → Details → DNS**, and add `127.0.0.1` as the DNS server. Remove or adjust competing servers only if appropriate for your network. The proxy must be reachable on the macOS host (for example, via Docker Desktop with the port published on loopback). VPNs, managed profiles, and scoped DNS resolvers may take precedence.

```zsh
networksetup -listallnetworkservices

sudo networksetup -setdnsservers "Wi-Fi" 127.0.0.1

networksetup -getdnsservers "Wi-Fi"

scutil --dns
```

```zsh
sudo networksetup -setdnsservers "Wi-Fi" Empty
```

### Windows 10/11
Open **Settings → Network & Internet → your active Wi-Fi/Ethernet connection → DNS server assignment → Edit** and configure manual DNS to `127.0.0.1` where supported. Ensure Docker Desktop publishes TCP and UDP port 53 to the Windows host loopback and that no other service occupies the port. Corporate policies, VPN clients, browser-specific DNS settings, and IPv6 may affect which resolver is actually used.

```powershell
Get-NetAdapter

Set-DnsClientServerAddress `
  -InterfaceAlias "Wi-Fi" `
  -ServerAddresses "127.0.0.1"

Get-DnsClientServerAddress -InterfaceAlias "Wi-Fi"

Clear-DnsClientCache
```

```powershell
Set-DnsClientServerAddress `
  -InterfaceAlias "Wi-Fi" `
  -ResetServerAddresses
```
### Verify and troubleshoot
```zsh
# Confirm Docker publishes TCP and UDP port 53
docker ps

# Query the local DNS proxy directly (requires dig)
dig @127.0.0.1 x.org
dig @127.0.0.1 x.org +tcp

# Inspect resolver ownership/configuration on Linux
ls -l /etc/resolv.conf
cat /etc/resolv.conf

sudo ss -lntup '( sport = :53 )'
```

A successful direct `dig` test confirms the proxy responds, **not** that every application uses it.  Test normal OS resolution separately (`getent hosts x.org` on Linux), and inspect `resolvectl status` where applicable.  Some browsers enable their own secure DNS; VPNs may inject dedicated resolvers;  and IPv6 DNS configuration may bypass the intended path.  Check both IPv4 and IPv6 behavior.  DNS encryption also does not prevent destination-IP or traffic-metadata observation.

**Availability:** This local setup creates a DNS dependency on the container and Docker daemon.  If they stop, ordinary DNS resolution can fail.  For production, consider health checks, restart policies, monitoring, controlled network access, and redundant resolvers.  The examples publish both UDP and TCP on port 53 to support standard DNS resolution, TCP fallback, and large DNS responses.  Verify connectivity over both protocols before configuring the operating system to use the local resolver.

## 🔐 DNS Privacy Considerations
Before configuring your operating system to use the local DNS proxy, ensure that the container is running and accessible on 127.0.0.1:53.

To minimize DNS leaks, avoid configuring external fallback DNS servers and review any DNS settings introduced by IPv6, VPN clients, network management services, or browsers with built-in encrypted DNS capabilities.

Bootstrap DNS queries may use traditional, unencrypted DNS when resolving upstream or source hostnames during initialization or refresh. Domains explicitly configured for split DNS are also forwarded through traditional DNS unless otherwise protected by the underlying network.

Keep in mind that encrypted DNS improves DNS privacy but does not provide full network anonymity or replace a VPN.

## ⚙ Configuration via Parameters

Configuration is handled at runtime using command-line flags:

| Flag | Description |
| :--- | --- |
| `--server=/domain/IP` | Forward a domain and its subdomains to traditional DNS. Repeat for additional domains; comma-separated upstream addresses are supported. |
| `--doh-server=NAME` | Select a single named encrypted upstream resolver. Despite its name, this flag is not limited to DoH. |
| `--nocache` | Disable native DNS caching and set `cache_size` to zero. |
| `--cachesize=N` | Set the native DNS cache capacity in entries (default: 128). |
| `--anonymized` | Select the dedicated DNSCrypt resolver list, disable DoH and ODoH, and configure anonymized routes. |
| `--relay=NAME[,NAME...]` | Override the default anonymized relay list. Does not activate anonymization on its own. |
| `--loglevel=LEVEL` | Set logging verbosity (default: NOTICE). Accepts numeric levels and case-insensitive names. |
| `--host=/domain/IP` | Define a custom DNS mapping for a hostname. Supports IPv4 and IPv6 addresses. Repeat for additional mappings. |
| `--hosts-file=PATH` | Load DNS cloaking rules from a file accessible inside the container. |
| `--host-ttl=N` | Set the TTL for cloaked DNS responses in seconds (default: 300). |
| `--host-ptr` | Enable reverse DNS (PTR) responses for cloaked IP addresses. Disabled by default. |
| `--block=PATTERN` | Block DNS queries matching the specified domain pattern. Repeat for additional rules. |
| `--allow=PATTERN` | Allow DNS queries matching the specified domain pattern. Repeat for additional rules. |
| `--blocklist=PATH` | Load domain blocking rules from a file accessible inside the container. |
| `--allowlist=PATH` | Load domain allowing rules from a file accessible inside the container. |
| `--block-ttl=N` | Set the TTL for rejected DNS responses in seconds (default: 60). |

### Split DNS

```zsh
docker run --rm --name dns-proxy \
  -p 127.0.0.1:53:5300/udp -p 127.0.0.1:53:5300/tcp \
  edelux/dns-proxy \
  --server=/default/192.168.122.1 \
  --server=/ec2.internal/10.18.0.2 \
  --server=/compute.internal/10.1.0.2,10.1.0.3
```

`default` is a domain suffix, not a catch-all upstream. Rules are generated in `/run/conf/forwarding-rules.txt` at startup. Forwarded queries use traditional DNS. The base TOML must enable `forwarding_rules` for these rules to take effect.

### DNS Cloaking

DNS cloaking allows the DNS proxy to return custom DNS responses for specific hostnames without relying on external DNS resolvers. It provides centralized hostname mappings, similar to a local hosts file, but accessible to all clients using the DNS proxy.

This feature is particularly useful for private infrastructure, development environments, internal services, and custom service discovery.

#### Inline hostname mappings

```zsh
docker run --rm --name dns-proxy \
  -p 127.0.0.1:53:5300/udp -p 127.0.0.1:53:5300/tcp \
  edelux/dns-proxy \
  --host=/argocd.internal/10.10.10.10 \
  --host=/grafana.internal/10.10.10.20 \
  --host=/registry.internal/10.10.10.30 \
  --host=/registry.internal/fd00::30 \
  --host-ttl=300 \
  --host-ptr
```

This configuration provides:

* Custom IPv4 (A) and IPv6 (AAAA) DNS responses.
* A configurable response TTL of 300 seconds.
* Reverse DNS (PTR) resolution for configured IP addresses.
* Local resolution without forwarding matching queries to upstream DNS resolvers.

TTL values must be integers between 0 and 2147483647 seconds.
Malformed inline rules, invalid TTL values, and missing or unreadable rule files cause the container to exit during initialization.

Rule files must follow the native dnscrypt-proxy cloaking syntax.

#### File-based hostname mappings

For larger environments, hostname mappings can be maintained in an external file.

Create a `cloaking-rules.txt` file:

```text
argocd.internal    10.10.10.10
grafana.internal   10.10.10.20
registry.internal  10.10.10.30
registry.internal  fd00::30
```

Mount the file into the container and reference it using `--hosts-file`:

```zsh
docker run --rm --name dns-proxy \
  -p 127.0.0.1:53:5300/udp -p 127.0.0.1:53:5300/tcp \
  -v "$PWD/cloaking-rules.txt:/etc/dns-proxy/cloaking-rules.txt:ro" \
  edelux/dns-proxy \
  --hosts-file=/etc/dns-proxy/cloaking-rules.txt \
  --host-ttl=300 \
  --host-ptr
```

Inline hostname mappings and file-based rules can be combined.

Cloaking rules are generated in `/run/conf/cloaking-rules.txt` at startup. The default TTL is 300 seconds, and reverse DNS resolution is disabled unless explicitly enabled.

#### Verify DNS cloaking

```zsh
# IPv4 resolution
dig @127.0.0.1 argocd.internal A

# IPv6 resolution
dig @127.0.0.1 registry.internal AAAA

# IPv4 reverse resolution
dig @127.0.0.1 -x 10.10.10.10

# IPv6 reverse resolution
dig @127.0.0.1 -x fd00::30

# DNS over TCP
dig @127.0.0.1 argocd.internal A +tcp
```

**Security considerations:** DNS cloaking intentionally overrides normal DNS resolution. Use trusted hostname mappings and restrict write access to external rule files. Cloaking does not replace TLS certificate validation, authentication, or network access controls.

### DNS Filtering

DNS filtering provides local DNS policy enforcement through configurable domain blocking and allowing rules.

It can be used to restrict access to unwanted domains, reduce advertising and tracking, mitigate exposure to known malicious domains, and enforce DNS policies across personal and enterprise infrastructure.

Filtering is performed locally by dnscrypt-proxy and does not depend on filtering policies provided by upstream DNS resolvers.

#### Inline filtering rules

```zsh
docker run --rm --name dns-proxy \
  -p 127.0.0.1:53:5300/udp -p 127.0.0.1:53:5300/tcp \
  edelux/dns-proxy \
  --block=example.com \
  --block=example.net \
  --block=example.org \
  --allow=example.org \
  --block-ttl=60
```

This configuration provides:

* Local blocking of explicitly configured domain patterns.
* Explicit domain allowing rules.
* A configurable rejection TTL of 60 seconds.
* DNS rejection responses using the REFUSED status.

TTL values must be integers between 0 and 2147483647 seconds.
Empty inline rules, rules containing whitespace or control characters, invalid TTL values, and missing or unreadable list files cause the container to exit during initialization.

#### File-based filtering rules

For centralized DNS policies or larger rule sets, blocking and allowing rules can be maintained in external files.

Create a `blocked-names.txt` file:

```text
# Blocked domains
example.com
example.net
example.org
*.tracking.example.org
```

Create an `allowed-names.txt` file:

```text
# Exceptions to blocking rules
example.org
```

Mount both files into the container:

```zsh
docker run --rm --name dns-proxy \
  -p 127.0.0.1:53:5300/udp -p 127.0.0.1:53:5300/tcp \
  -v "$PWD/blocked-names.txt:/etc/dns-proxy/blocked-names.txt:ro" \
  -v "$PWD/allowed-names.txt:/etc/dns-proxy/allowed-names.txt:ro" \
  edelux/dns-proxy \
  --blocklist=/etc/dns-proxy/blocked-names.txt \
  --allowlist=/etc/dns-proxy/allowed-names.txt \
  --block-ttl=60
```

Inline filtering rules and file-based rules can be combined. Rule files use the native dnscrypt-proxy domain pattern syntax.

Allowing rules take precedence over matching blocking rules, allowing administrators to define exceptions to broader blocking policies.

Filtering rules are generated at startup in:

* `/run/conf/blocked-names.txt`
* `/run/conf/allowed-names.txt`

The default rejection TTL is 60 seconds.

#### Verify DNS filtering

```zsh
# Blocked domain
dig @127.0.0.1 example.com A

# Allowed domain
dig @127.0.0.1 example.org A

# Regular upstream resolution
dig @127.0.0.1 github.com A

# Filtering over TCP
dig @127.0.0.1 example.com A +tcp
```

Blocked queries return a DNS response with the REFUSED status. Compatible versions may also include Extended DNS Error (EDE) code 17, indicating that the query was filtered.

Example response:

```text
status: REFUSED
EDE: 17 (Filtered)
```

#### Security considerations

DNS filtering provides an additional layer of security and policy enforcement, but it is not a replacement for firewalls, endpoint protection, secure web gateways, or network segmentation.

Applications using independent DNS resolvers, encrypted DNS, or direct IP connections may bypass local DNS filtering policies.

Use trusted rule sources, review allowlist exceptions, and consider memory consumption when deploying large filtering lists in resource-constrained environments.

### Anonymized DNSCrypt

```zsh
docker run --rm --name dns-proxy \
  -p 127.0.0.1:53:5300/udp -p 127.0.0.1:53:5300/tcp \
  edelux/dns-proxy --anonymized --relay=anon-relay-ams,anon-relay-par
```

The default anonymized resolver list is `cs-fl`, `cs-ga`, `cs-nyc`, `dnscrypt.ca-ipv4`, `scaleway-fr`, `cs-pt`, `cs-nl`, and `cs-london`. The default relay list is `anon-relay-ams`, `anon-relay-par`, `anon-cs-md`, `anon-cs-fi`, `anon-cs-nl`, `anon-cs-pt`, `anon-ibksturm`, and `anon-kama`.

The generated configuration sets `skip_incompatible = true`, `direct_cert_fallback = false`, and `server_name='*'`. Relay selection can be specified before or after `--anonymized`. Resolver and relay availability depends on the signed upstream catalogs and network connectivity. Explicit resolver names are not a substitute for independently verifying provider policies and protocol compatibility. Prefer independent relay and resolver operators.

Do not combine `--doh-server=` with `--anonymized` in this release: resolver selection is order-dependent. Specify `--anonymized` only once. Bootstrap and split DNS traffic are not covered by anonymized routing.

### Logging

| Level | Name |
| ---: | --- |
| 0 | DEBUG — Detailed diagnostic output for troubleshooting. |
| 1 | INFO |
| 2 | NOTICE (default) |
| 3 | WARNING |
| 4 | ERROR |
| 5 | CRITICAL |
| 6 | FATAL |
| 7 or higher | QUIET — Completely silent, with no service output. |

## ♻ Default Settings

The base configuration is copied to `/run/conf/dnscrypt-proxy.toml` at startup and modified by the entrypoint according to the supplied flags.

```toml
user_name = 'nobody'
listen_addresses = ['0.0.0.0:5300']

cache = true
cache_size = 128
cache_min_ttl = 0
cache_max_ttl = 86400
cache_neg_min_ttl = 0
cache_neg_max_ttl = 60

timeout = 5000
keepalive = 30
max_clients = 64

lb_strategy = 'ph'
lb_estimator = true
server_names = ['cloudflare', 'wikimedia', 'nextdns', 'libredns', 'fdn', 'comss.one', 'bortzmeyer', 'scaleway-fr']

log_level = 2
use_syslog = false
require_nolog = true
require_dnssec = true
require_nofilter = true

ignore_system_dns = true
bootstrap_resolvers = ['9.9.9.9:53', '8.8.8.8:53']
netprobe_timeout = 60
netprobe_address = '9.9.9.9:53'

ipv4_servers = true
ipv6_servers = false
block_ipv6 = false
block_unqualified = true
block_undelegated = true

dnscrypt_servers = true
odoh_servers = false
doh_servers = true

cert_refresh_concurrency = 2
cert_refresh_delay = 240

forwarding_rules = '/run/conf/forwarding-rules.txt'

cloaking_rules = '/run/conf/cloaking-rules.txt'
cloak_ttl = 300
cloak_ptr = false

blocked_query_response = 'refused'
reject_ttl = 60

[blocked_names]
  blocked_names_file = '/run/conf/blocked-names.txt'

[allowed_names]
  allowed_names_file = '/run/conf/allowed-names.txt'

[sources]
  [sources.'public-resolvers']
    cache_file = '/var/cache/dnscrypt-proxy/public-resolvers.md'
    minisign_key = 'RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3'
    refresh_delay = 72
    urls = ['https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/public-resolvers.md',
      'https://download.dnscrypt.info/resolvers-list/v3/public-resolvers.md']
  [sources.relays]
    cache_file = '/var/cache/dnscrypt-proxy/relays.md'
    minisign_key = 'RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3'
    refresh_delay = 73
    urls = ['https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/relays.md',
      'https://download.dnscrypt.info/resolvers-list/v3/relays.md']
```

ODoH is disabled in the supplied configuration. The local listener serves traditional DNS over UDP and TCP, not HTTPS.

## 📦 Package Inventory
The image includes Debian package metadata to support software inventory, security auditing, and vulnerability assessment.

Inspect the extracted package inventory:
```zsh
docker run --rm --entrypoint /usr/bin/cat edelux/dns-proxy /var/lib/dpkg/list.txt
```

Inspect the Debian package status metadata:
```zsh
docker run --rm --entrypoint /usr/bin/cat edelux/dns-proxy /var/lib/dpkg/status
```

The runtime includes `dpkg` and `dpkg-query` for inventory inspection, but not APT or a complete Debian package installation environment. Metadata describes extracted packages rather than a conventionally installed Debian system. The CA bundle is generated in the build stage; `ca-certificates` is retained in the inventory for version tracking. Rebuild the image to apply Debian package and CA updates.

```zsh
docker run --rm --entrypoint dpkg-query edelux/dns-proxy -W ca-certificates
```

## 📦 Architecture Support
* amd64
* arm64
* riscv64 
* ppc64le
* s390x

## ✅ Use Cases
* Lightweight encrypted DNS proxy for secure-by-default setups
* Internal DNS resolver for cloud environments (e.g. AWS, GCP)
* Drop-in replacement for public resolvers in private infrastructure
* Self-hosted DNS gateway for IoT, edge, or containerized environments
* Centralized hostname mappings for private services and development environments.
* Custom DNS resolution for internal cloud and Kubernetes infrastructure.
* Local DNS filtering for advertising, tracking, and unwanted domains.
* DNS-based security policy enforcement through configurable blocklists and allowlists.
* Additional protection against known malicious domains using trusted filtering rules.

## 🔐 Security & Footprint
* The DNS service drops privileges to the nobody user after initialization.
* The service listens on the unprivileged container port `5300` (UDP and TCP), avoiding the need for elevated privileges or `NET_BIND_SERVICE` to bind the DNS listener. Docker maps host port `53` to container port `5300`.
* Minimal runtime filesystem built from Docker's scratch base image.
* Contains only the selected Debian packages and required runtime files.
* No APT, cron daemon, or unnecessary background services.
* Reduced attack surface through a minimal set of runtime dependencies.
* Supports read-only root filesystems and restricted Linux capabilities.
* Includes Debian package metadata for security auditing and vulnerability assessment.

## 🛠 Build Philosophy
* Based on official Debian Stable packages.
* Multi-stage build with a scratch runtime image.
* Uses dpkg -x to extract selected Debian packages without installing them into the runtime image.
* Includes only the runtime dependencies required by the selected components.
* Preserves package metadata for software inventory and vulnerability assessment.
* No runtime package installation; dpkg metadata and inspection tools are retained.
* Focused on minimalism, security, transparency, and reproducibility.

## 📎 Links
* **GitHub:** [edelux/dns-proxy](https://github.com/edelux/dns-proxy)
* **Docker Hub:** [edelux/dns-proxy](https://hub.docker.com/r/edelux/dns-proxy)

## ✨ License
This project is released under the [MIT License](LICENSE)
