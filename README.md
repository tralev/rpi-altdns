# altdns: a home DNS gateway to alternative namespaces and overlay networks

One small Linux machine on your home network answers DNS for every device.
Pi-hole blocks ads, then sends each name ending to the container that can
resolve it: OpenNIC, Handshake, `.eth` / Unstoppable / `.sol`, `.fn`, ALFIS,
GNUnet, Session (`.loki`), meshname. A local web server (Caddy) gives the
tools friendly HTTPS names, an overlay proxy reaches Yggdrasil, Mycelium and
Session addresses, a Reticulum node serves Sideband and other LXMF phones at
home, and four retro proxies serve the modern web to old browsers.

Nothing is opened to the internet. Every service runs in a container, built
from Debian 13 with apt packages wherever Debian has them (Pi-hole and IPFS
use their official images). Release downloads are checked against a pinned
SHA-256 or a GPG signature, source code is pinned to a commit, and systemd
starts the containers in dependency order at boot.

![How requests flow through altdns](docs/altdns-diagram.png)

## What you need

| | |
|---|---|
| Machine | Raspberry Pi 5 with 16 GB (tested), or any 64-bit Intel/AMD PC. 8 GB works with a smaller IPFS cache (see Memory) |
| System | Debian 13 "trixie" or Raspberry Pi OS based on it, 64-bit (arm64 or amd64) |
| Disk | About 12 GB free for Docker images |
| Network | A fixed address for the machine (a DHCP reservation in your router) |
| Free ports | 53, 80, 443, 1080, 4242, 8118, 8180-8183 (on `BIND_IP`, see Settings) |

## Install

Copy this folder to the machine, for example to `~/altdns`, owned by the
user who will run it (not root). Then, on the machine:

```sh
sudo bash ~/altdns/phase1-system.sh      # Docker from Debian, logs in RAM
# log out and back in (docker group)
bash ~/altdns/setup.sh                   # checks, .env, build, CA, login
sudo sh ~/altdns/systemd/install.sh      # start everything, now and at boot
```

`setup.sh` checks the machine first and stops with a clear message if
something is missing (memory limits off, a busy port, Docker too old, ...).
`bash setup.sh --check` runs only the checks. It is safe to run again.

Raspberry Pi only: memory limits for containers are off by default. If
`setup.sh` reports it, add ` cgroup_enable=memory` to the end of the single
line in `/boot/firmware/cmdline.txt` and reboot.

## Settings

`setup.sh` creates `.env` from `env.example` and detects what it can:

| Setting | Meaning | Default |
|---|---|---|
| `LAN_IP` | This machine's fixed address | detected |
| `LAN_CIDR` | Home network range(s) allowed to use the overlay proxy | detected |
| `BIND_IP` | Address the ports listen on: `0.0.0.0` (all IPv4) or `LAN_IP`. Use `LAN_IP` on Ubuntu, whose own resolver holds 127.0.0.53:53 (`setup.sh` says so) | `0.0.0.0` |
| `LOCAL_DOMAIN` | Local web names: `pihole.<domain>`, `ipfs.<domain>`, ... | `home.arpa` |
| `CA_NAME` | Name on the local root certificate | `altdns` |
| `TZ` | Time zone | detected |
| `IPFS_CACHE_GB`, `IPFS_MEM` | IPFS RAM store and its memory cap | `4`, `5g` |
| `HELIOS_CHECKPOINT` | Ethereum checkpoint for the light client's first start | fetched |
| `HNS_TLDS`, `UNS_*_TLDS`, `ALFIS_TLDS` | Which endings go to which resolver | lists from Dec 2026 |
| `WAYBACK_DATE` | Date WaybackProxy shows the web from | `20011025` |
| `COMPOSE_PROFILES` | Optional parts, comma-separated: `search` (see [Optional: search](#optional-search)) | empty |
| `YACY_STORE`, `YACY_HEAP`, `YACY_MEM`, ... | YaCy's index on disk or in RAM, and its memory (only with `search`) | `disk`, `1024m`, `1536m` |

Values can also be given on the command line the first time:
`LAN_IP=192.168.1.20 LOCAL_DOMAIN=home.arpa bash setup.sh`.
After changing `.env`, run `bash setup.sh --config` and then
`sudo systemctl restart altdns.target`.

`LOCAL_DOMAIN` never needs a real domain: Pi-hole answers those names inside
your home only, and the local certificate authority may sign nothing else
(X.509 name constraint), so a stolen key could not impersonate other sites.
`home.arpa` is reserved for exactly this use. A subdomain of a domain you own
works too.

`.env` holds the hash of the web login, the Reticulum `RNS_RPC_KEY`, and
`ui-password.txt` the password: never share any of them. Everything else in this folder holds no secrets; keys,
identities and the root certificate are created on the machine itself.

## Set up your devices

1. **DNS.** Point devices at `LAN_IP`, best for the whole home in your
   router's DHCP settings, or per device.
   *IPv6:* if your router also announces its own IPv6 DNS server, devices
   may ask the router instead and alternative names fail at random. Turn off
   the router's IPv6 DNS announcement (RDNSS / DHCPv6 DNS), or on Windows run
   in an Administrator PowerShell:
   `netsh interface ipv6 set interface "Wi-Fi" rabaseddnsconfig=disabled`
2. **Certificate.** Download `http://ca.<LOCAL_DOMAIN>/<CA_NAME>-root.crt`,
   compare its SHA-256 with the one `setup.sh` printed, and import it as a
   trusted root (Windows: `Import-Certificate -FilePath <file>
   -CertStoreLocation Cert:\CurrentUser\Root`).
3. **Overlay networks (optional).** Use the proxy setup script
   `http://pac.<LOCAL_DOMAIN>/proxy.pac`: only `.ygg .loki .sesh .meship
   .gns.alt ...` and Yggdrasil (`2xx:`/`3xx:`) and Mycelium (`4xx:`/`5xx:`)
   addresses go through the proxy. Write addresses in brackets:
   `http://[54b:83ab:...]/`.
4. **Sideband / LXMF phones (optional).** In Sideband: Connectivity → add a
   *TCP Client* interface to `LAN_IP` port 4242, then Settings → Propagation
   → set the node to the hash from
   `docker compose logs lxmd | grep "Propagation Node started"`. Messages for
   you wait on this machine while the phone is offline (64 MB store; set
   `LXMD_STORAGE_MB` in `compose.yaml`). The node takes messages only from
   clients and syncs with no other node, so it may show as "disabled" in
   lists of nearby nodes: enter the hash by hand. The same node relays for
   MeshChat (`enable_transport`), so phones at home reach the wider Reticulum
   network through the Pi's public peers.
5. **Old browsers (optional).** HTTP proxy `LAN_IP` port 8180 (WebOne) or
   8183 (WaybackProxy); or open `http://wrp.<LOCAL_DOMAIN>`,
   `http://browservice.<LOCAL_DOMAIN>` or `http://frogfind.<LOCAL_DOMAIN>`.

## Security

- **What is reachable.** Only the ports listed under "What you need"
  (53 DNS, 80/443 web, 1080/8118 overlay proxy, 4242 Reticulum, 8180-8183
  retro proxies), on IPv4 only:
  if this machine has a public IPv6 address, none of them listen on it.
  Do not forward any of them in your router.
- **The overlay proxy** (1080, 8118) takes clients from `LAN_CIDR` and the
  Docker network only, and reaches only the overlays and the public
  internet: a firewall in its container refuses this machine, the Docker
  networks and your home network, so a name that points at `127.0.0.1` or
  `192.168.x.x` cannot be used to open internal pages. Nothing arriving
  from Yggdrasil, Mycelium or Session can open a connection into it.
- **Web interfaces without a login of their own** (MeshChat, Hyphanet) sit
  on an internal Docker network (`altdns-ui`) that only Caddy shares, and
  Caddy asks for the web login. The retro browsers cannot reach them
  directly. YaCy (optional) has a password of its own, random, which only
  Caddy uses, and it answers only Caddy and SearXNG.
- **Local certificates.** The root certificate may only sign names under
  `LOCAL_DOMAIN`, so even a stolen key could not impersonate other sites.
- **Blockchain names** are proven or majority-checked as described below;
  the IPFS content is checked against its hash.
- **Secrets** stay on the machine: `.env` (web-login hash, `RNS_RPC_KEY`),
  `ui-password.txt`, and the keys inside the Docker volumes. They are listed
  in `.gitignore`.

## Pages

| Address | What |
|---|---|
| `https://pihole.<LOCAL_DOMAIN>` | Pi-hole admin |
| `https://ipfs.<LOCAL_DOMAIN>/ipfs/<cid>` | IPFS gateway |
| `https://meshchat.<LOCAL_DOMAIN>` | Reticulum MeshChat (web login) |
| `https://hyphanet.<LOCAL_DOMAIN>` | Hyphanet (web login) |
| `http://vitalik.eth` and other blockchain names | Their websites, from IPFS |
| `https://search.<LOCAL_DOMAIN>` | SearXNG (optional `search` part) |
| `https://yacy.<LOCAL_DOMAIN>` | YaCy admin (optional, web login) |

The web login is in `ui-password.txt`; change it with
`sh set-ui-login.sh <user>` (or `--random`).

## Optional: search

Off by default. `COMPOSE_PROFILES=search` in `.env`, then
`bash setup.sh` and `sudo sh systemd/install.sh`, adds two containers
(about 2 GB more RAM):

- **SearXNG** at `https://search.<LOCAL_DOMAIN>` (and plain `http://` for
  old browsers). It asks public search engines for you, without cookies or
  your browser's details, and adds results from the local YaCy. No login,
  nothing kept on disk. Search only YaCy with `!yl <words>`.
- **YaCy**, a private crawler for the sites no public engine has: Yggdrasil,
  Mycelium, `.loki`, ALFIS and meshname sites (fetched through the overlay
  proxy), `.eth` and Handshake sites. It starts from `yacy/seeds.txt` (edit
  freely), follows each site 3 links deep (`YACY_CRAWL_DEPTH`), and visits
  them again weekly. Its peer-to-peer index sharing is off and stays off
  (`yacy/start.sh` sets it at every start), so it neither sends your index
  to strangers nor crawls for them. Admin pages: `https://yacy.<LOCAL_DOMAIN>`
  with the web login.

YaCy writes to disk while it crawls. On an SD card set `YACY_STORE=ram`: the
index lives in RAM (`YACY_RAM_SIZE`, raise `YACY_MEM` by the same amount),
is loaded from disk at start and written back once at a clean stop, so a
power cut loses only what was crawled since it started.

## How blockchain names are checked

| Names | Checked by | Strength |
|---|---|---|
| `.eth`, Unstoppable names on Ethereum | Helios light client: Merkle proofs against Ethereum's validator-signed state | Proof |
| Unstoppable names on Base (`UNS_BASE_TLDS`) | Merkle proofs against the output root Base posts on Ethereum, read through Helios | Proof, but the state is up to about an hour old |
| Unstoppable names on Polygon (`UNS_POL_TLDS`) | 3 independent RPC providers must give identical answers | Majority, not a proof |
| `.sol` | 2 independent RPC providers must give identical finalized data | Majority, not a proof |

Every answer says how it was checked: `nslookup -type=TXT <name> <LAN_IP>`,
or the `X-Web3-Verify` header of the page. If providers disagree, or send a
proof that does not verify, the name gets no answer (SERVFAIL) and
`docker compose logs web3-bridge` shows `DISAGREE` or `bad proof`. If no
valid Base proof can be had at all (providers down, registry upgraded),
Base names fall back to the provider majority and say so.
Providers are set in `compose.yaml` (`BASE_RPCS`, `POLYGON_RPCS`,
`SOLANA_RPCS`, `QUORUM_MIN`). The IPFS content itself is always checked
against its hash.

## Day to day

```sh
systemctl list-units 'altdns@*'                 # what runs
sudo systemctl restart altdns@<name>            # restart one container
sudo systemctl stop altdns@<name>               # stop one until next boot
docker compose logs -f <name>                   # follow its log
docker compose pull && docker compose build --pull && sudo systemctl restart altdns.target   # update
```

A container stopped with plain `docker stop` is started again by systemd
after 5 seconds; use `systemctl stop` instead. At boot, home DNS (unbound,
Pi-hole) starts first, then the backends, then the web and proxy front ends;
on a Raspberry Pi 5 everything is ready about 70 s after power-on. Handshake
names answer about 3 minutes later (hnsd keeps its headers in RAM).

## Boot order and memory

![Boot order and memory caps](docs/altdns-boot.png)

All memory caps together come to about 15 GB, so a 16 GB machine never
runs out even in the worst case; in practice about 3-4 GB are in use. On 8 GB set
`IPFS_CACHE_GB=1` and `IPFS_MEM=2g` (saves 3 GB); Hyphanet (2.75 GB cap) is the
next biggest.

## Things that change over time

- `HELIOS_CHECKPOINT` is only needed for Helios's very first start and must
  be recent (under about two weeks): `setup.sh` fetches it and checks it
  against a second source.
- Public peers and servers named in `compose.yaml` (Yggdrasil, Mycelium and
  Reticulum peers, Ethereum/Polygon/Base/Solana RPC providers: only two keyless Solana
  providers were left in December 2026, OpenNIC resolvers in
  `unbound/make-opennic.sh`) and the ending lists in `.env` were checked in
  December 2026 and may need refreshing.
- GNUnet's bootstrap server was down in December 2026, so `.gns.alt` names
  may not resolve until it returns.
- Pi-hole uses its official `latest` image, so the update command above
  brings its security fixes; everything else changes only when its pinned
  version in a Dockerfile or `compose.yaml` is raised.

## Changing the Docker networks

The containers use two fixed networks, `172.30.53.0/24` (`altdns`) and
`172.30.54.0/24` (`altdns-ui`, internal); `setup.sh` checks that they are
free. If one is not, replace `172.30.53.` or `172.30.54.` everywhere in this
folder (`grep -rl 172.30.5 .`) with another free /24, then build again.

## Remove

```sh
sudo sh systemd/uninstall.sh        # remove the services (containers keep running)
docker compose down                 # stop and delete the containers
docker compose down --volumes       # ...and their data (CA, keys, chains)
```
Then put your devices' DNS back to automatic.
