#!/usr/bin/env bash
# "check && ok ... || bad ..." is used on purpose: ok() only prints
# shellcheck disable=SC2015
#
# altdns setup: checks this machine, writes .env, builds the images, creates
# the local root CA and the web login. Run it as the (non-root) user who owns
# this folder, after "sudo bash phase1-system.sh". Safe to re-run any time.
#
#   bash setup.sh            checks + .env + build + CA + login
#   bash setup.sh --check    only the checks
#   bash setup.sh --config   checks + .env + generated files (no build)
#
# Values can be given up front, e.g.:
#   LAN_IP=192.168.1.20 LOCAL_DOMAIN=home.arpa bash setup.sh
# Otherwise empty values in .env are detected; existing values are kept.
set -eu
cd "$(dirname "$(readlink -f "$0")")"
MODE=${1:-all}
case "$MODE" in all|--check|--config) ;; *) echo "usage: bash setup.sh [--check|--config]" >&2; exit 2;; esac

FAIL=0
ok()   { printf '  \033[32mok\033[0m    %s\n' "$*"; }
warn() { printf '  \033[33mwarn\033[0m  %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; FAIL=1; }
step() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]; }  # $1 >= $2
getkv() { [ -f .env ] && sed -n "s/^$1=//p" .env | tail -n1 | sed -e "s/^'\(.*\)'\$/\1/" -e 's/^"\(.*\)"$/\1/' || true; }
# the address that would be used as LAN_IP if .env has none
dev=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p')
det_ip=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
# where the published ports will listen (command line > .env > every address)
BIND=${BIND_IP:-$(getkv BIND_IP)}; BIND=${BIND:-0.0.0.0}

[ "$(id -u)" != 0 ] || { echo "run setup.sh as your normal user, not root (sudo only for phase1-system.sh and systemd/install.sh)" >&2; exit 1; }

# ------------------------------------------------------------------ checks
step "Checking this machine"
# shellcheck disable=SC1091
. /etc/os-release
if [ "${ID:-}" = debian ] && [ "${VERSION_CODENAME:-}" = trixie ]; then ok "OS: $PRETTY_NAME"
else warn "OS: ${PRETTY_NAME:-unknown} - tested on Debian 13 (trixie) / Raspberry Pi OS only"; fi

case "$(uname -m)" in
  aarch64|arm64) ok "architecture: arm64" ;;
  x86_64|amd64)  ok "architecture: amd64 (Raspberry Pi 5 is the tested machine)" ;;
  *) bad "architecture $(uname -m): only arm64 and amd64 have pinned downloads" ;;
esac

if ! docker info >/dev/null 2>&1; then
  bad "docker does not work for $(id -un) without sudo: run 'sudo bash phase1-system.sh', then log out and in again"
  DOCKER=0
else
  DOCKER=1
  dv=$(docker version --format '{{.Server.Version}}' 2>/dev/null || echo 0)
  ver_ge "$dv" 25.0 && ok "Docker $dv" || bad "Docker $dv: need 25 or newer (health check start_interval)"
  cv=$(docker compose version --short 2>/dev/null || echo 0); cv=${cv#v}
  ver_ge "$cv" 2.20 && ok "Docker Compose $cv" || bad "Docker Compose ${cv:-missing}: need 2.20 or newer"
  docker buildx version >/dev/null 2>&1 && ok "Docker Buildx present" || bad "docker buildx missing (package docker-buildx): needed to build for the right architecture"
fi

if grep -qw memory /sys/fs/cgroup/cgroup.controllers 2>/dev/null; then ok "memory limits (cgroup) enabled"
else
  bad "memory limits (cgroup memory) are off, so container memory caps would be ignored"
  [ -f /boot/firmware/cmdline.txt ] && echo "        Raspberry Pi: add ' cgroup_enable=memory' to the end of the single line in /boot/firmware/cmdline.txt, then reboot"
fi

[ -c /dev/net/tun ] && ok "/dev/net/tun present (Yggdrasil, Session Router)" || bad "/dev/net/tun missing: sudo modprobe tun"

mem_gb=$(awk '/^MemTotal/ {printf "%d", $2/1048576 + 0.5}' /proc/meminfo)
if [ "$mem_gb" -ge 15 ]; then ok "RAM: ${mem_gb} GB"
else warn "RAM: ${mem_gb} GB - the memory caps add up to about 15 GB. On 8 GB set IPFS_CACHE_GB=1 and IPFS_MEM=2g in .env"; fi

if [ "$DOCKER" = 1 ]; then
  root=$(docker info --format '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)
  free_gb=$(df -P "$(dirname "$root")" | awk 'NR==2 {printf "%d", $4/1048576}')
  [ "$free_gb" -ge 12 ] && ok "disk: ${free_gb} GB free for Docker" || warn "disk: only ${free_gb} GB free for Docker; the images need about 10 GB"

  if [ -n "$(docker ps -q --filter name='^pihole$')" ]; then
    ok "ports: altdns already running, port check skipped"
  else
    # A listener collides when either side listens on every address, or both
    # use the same one: 127.0.0.53:53 is fine next to BIND_IP=<LAN_IP>.
    busy="" wild=0
    for spec in 53/tcp 53/udp 80/tcp 443/tcp 1080/tcp 4242/tcp 8118/tcp 8180/tcp 8181/tcp 8182/tcp 8183/tcp; do
      p=${spec%/*}; fl=-Hltn; [ "${spec#*/}" = udp ] && fl=-Hlun
      for a in $(ss "$fl" "sport = :$p" 2>/dev/null | awk '{print $4}'); do
        h=${a%:*}; h=${h%%\%*}            # drop ":port", then "%interface"
        case "$h" in 0.0.0.0|'*'|'[::]') any=1 ;; *) any=0 ;; esac
        if [ "$BIND" = 0.0.0.0 ] || [ "$any" = 1 ] || [ "$h" = "$BIND" ]; then
          busy="$busy $spec($h)"; [ "$any" = 1 ] && wild=1; break
        fi
      done
    done
    if [ -z "$busy" ]; then ok "ports 53 80 443 1080 4242 8118 8180-8183 are free on $BIND"
    elif [ "$BIND" = 0.0.0.0 ] && [ "$wild" = 0 ]; then
      bad "ports in use on other local addresses:$busy"
      echo "        Let altdns listen on this machine's LAN address only: set BIND_IP=${det_ip:-<LAN_IP>} in .env,"
      echo "        or run: BIND_IP=${det_ip:-<LAN_IP>} bash setup.sh"
    else
      bad "ports in use:$busy (on Ubuntu, systemd-resolved holds 127.0.0.53:53: set BIND_IP, see env.example)"
    fi
  fi

  for net in altdns:53 altdns-ui:54; do
    name=${net%:*}; sub="172.30.${net#*:}"
    if docker network inspect "$name" >/dev/null 2>&1; then ok "Docker network $name exists"
    elif ip -4 route | grep -q "^${sub//./\\.}\\." || docker network ls -q | xargs -r docker network inspect --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' | grep -q "${sub//./\\.}\\."; then
      bad "$sub.0/24 is already used here; altdns needs it for its network $name (see README: changing the Docker networks)"
    else ok "$sub.0/24 is free for the Docker network $name"; fi
  done
fi

[ "$MODE" = --check ] && { [ "$FAIL" = 0 ] && echo "All checks passed." || echo "Fix the FAIL lines above, then run setup.sh again."; exit "$FAIL"; }
[ "$FAIL" = 0 ] || { echo; echo "Fix the FAIL lines above, then run setup.sh again."; exit 1; }

# -------------------------------------------------------------------- .env
step "Settings (.env)"
setkv() {  # replace KEY=... (or append it), value taken literally
  ( umask 077
    K="$1" V="$2" awk 'BEGIN{k=ENVIRON["K"]; v=ENVIRON["V"]; done=0}
      index($0, k "=")==1 {print k "=" v; done=1; next} {print}
      END{if(!done) print k "=" v}' .env > .env.tmp && cat .env.tmp > .env && rm -f .env.tmp )
}
if [ ! -f .env ]; then
  (umask 077; cp env.example .env); ok "created .env from env.example"
fi
chmod 600 .env
# add settings that are new in env.example (keeps every existing value)
while IFS= read -r line; do
  case "$line" in [A-Z]*=*) k=${line%%=*}; grep -q "^$k=" .env || { echo "$line" >> .env; ok "added new setting $k"; } ;; esac
done < env.example
# values given on the command line win
for k in LAN_IP LAN_CIDR BIND_IP LOCAL_DOMAIN CA_NAME TZ IPFS_CACHE_GB IPFS_MEM COMPOSE_PROFILES; do
  [ -n "${!k:-}" ] && setkv "$k" "${!k}"
done

if [ -z "$(getkv LAN_IP)" ]; then
  [ -n "$det_ip" ] || { bad "could not detect LAN_IP: set it in .env"; exit 1; }
  setkv LAN_IP "$det_ip"; ok "LAN_IP detected: $det_ip (interface $dev)"
fi
LAN_IP=$(getkv LAN_IP)
if ip -4 -o addr show | grep -q " inet $LAN_IP/"; then
  ok "LAN_IP $LAN_IP is on this machine"
  ip -4 -o addr show | grep " inet $LAN_IP/" | grep -q dynamic \
    && warn "LAN_IP $LAN_IP comes from DHCP: reserve it for this machine in your router, or devices lose DNS when it changes"
else bad "LAN_IP $LAN_IP is not an address of this machine"; exit 1; fi
if [ -z "$(getkv LAN_CIDR)" ]; then
  idev=$(ip -4 -o addr show | awk -v ip="$LAN_IP" '$4 ~ "^" ip "/" {print $2; exit}')
  cidr=$(ip -4 route show dev "$idev" scope link 2>/dev/null | awk -v ip="$LAN_IP" '$0 ~ "src " ip {print $1; exit}')
  [ -n "$cidr" ] || { bad "could not detect LAN_CIDR: set it in .env (e.g. 192.168.1.0/24)"; exit 1; }
  setkv LAN_CIDR "$cidr"; ok "LAN_CIDR detected: $cidr"
fi
BIND=$(getkv BIND_IP)
if [ -z "$BIND" ] || [ "$BIND" = 0.0.0.0 ]; then :
elif [ "$BIND" = "$LAN_IP" ]; then ok "ports listen on LAN_IP $LAN_IP only (BIND_IP)"
else bad "BIND_IP $BIND must be 0.0.0.0 or LAN_IP ($LAN_IP)"; exit 1; fi
if [ -z "$(getkv TZ)" ] || [ "$(getkv TZ)" = Etc/UTC ]; then
  tz=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || true)
  [ -n "$tz" ] && [ "$tz" != "$(getkv TZ)" ] && { setkv TZ "$tz"; ok "TZ detected: $tz"; }
fi
if ! getkv RNS_RPC_KEY | grep -Eq '^[0-9a-f]{64}$'; then
  setkv RNS_RPC_KEY "$(od -An -tx1 -N32 /dev/urandom | tr -d ' \n')"
  ok "made RNS_RPC_KEY (MeshChat and the message store share it)"
fi
# optional parts (COMPOSE_PROFILES, comma-separated)
PROFILES=$(getkv COMPOSE_PROFILES | tr -d "\"' ")
for p in ${PROFILES//,/ }; do
  case "$p" in
    search)
      ok "optional part: search (SearXNG + YaCy, about 2 GB more RAM)"
      if ! getkv SEARXNG_SECRET | grep -Eq '^[0-9a-f]{64}$'; then
        setkv SEARXNG_SECRET "$(od -An -tx1 -N32 /dev/urandom | tr -d ' \n')"; ok "made SEARXNG_SECRET"
      fi
      if ! getkv YACY_ADMIN_PW | grep -Eq '^[A-Za-z0-9]{24,}$'; then
        setkv YACY_ADMIN_PW "$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)"
        ok "made YaCy's admin password (Caddy logs in to YaCy with it; you only need the web login)"
      fi
      setkv YACY_AUTH "$(printf 'admin:%s' "$(getkv YACY_ADMIN_PW)" | base64 -w0)" ;;
    *) bad "COMPOSE_PROFILES: unknown part '$p' (known: search)"; exit 1 ;;
  esac
done
LOCAL_DOMAIN=$(getkv LOCAL_DOMAIN)
echo "$LOCAL_DOMAIN" | grep -Eq '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]$' \
  || { bad "LOCAL_DOMAIN '$LOCAL_DOMAIN' is not a valid lower-case domain (e.g. home.arpa)"; exit 1; }
for k in LAN_IP LAN_CIDR BIND_IP LOCAL_DOMAIN CA_NAME TZ IPFS_CACHE_GB IPFS_MEM COMPOSE_PROFILES; do printf '        %-16s %s\n' "$k" "$(getkv $k)"; done

step "Generated files"
sed "s/@LAN_IP@/$LAN_IP/g" caddy/pac/proxy.pac.in > caddy/pac/proxy.pac
ok "caddy/pac/proxy.pac (proxy at $LAN_IP)"
chmod 755 systemd/wait-ready.sh
docker compose config -q && ok "compose.yaml + .env are valid" || { bad "docker compose config failed"; exit 1; }

[ "$MODE" = --config ] && { echo; echo "Settings done. Next: bash setup.sh (build), then sudo sh systemd/install.sh"; exit 0; }

# ------------------------------------------------------------------- build
step "Building images (on a Raspberry Pi 5: 30-60 minutes the first time; GNUnet compiles from source)"
docker compose pull pihole ipfs
# all images, including the one-shot ca-init and the optional parts in use
# (a --profile option replaces COMPOSE_PROFILES, so both are listed)
set -- --profile setup
for p in ${PROFILES//,/ }; do set -- "$@" --profile "$p"; done
docker compose "$@" build
ok "images built"

step "Ethereum checkpoint for Helios"
if docker volume inspect altdns_helios-data >/dev/null 2>&1; then
  ok "Helios already has its own state; it keeps it up to date (no new checkpoint needed)"
else
  # latest finalized beacon block root from one source, confirmed by a second
  cp_out=$(docker run --rm --entrypoint sh altdns/helios:local -c '
    a=$(curl -fsS -m 30 https://ethereum-beacon-api.publicnode.com/eth/v1/beacon/headers/finalized) || exit 1
    root=$(echo "$a" | grep -o "\"root\":\"0x[0-9a-f]*\"" | head -n1 | cut -d\" -f4)
    slot=$(echo "$a" | grep -o "\"slot\":\"[0-9]*\"" | head -n1 | cut -d\" -f4)
    b=$(curl -fsS -m 30 "https://lodestar-mainnet.chainsafe.io/eth/v1/beacon/headers/$slot" || true)
    root2=$(echo "$b" | grep -o "\"root\":\"0x[0-9a-f]*\"" | head -n1 | cut -d\" -f4)
    echo "$root $slot ${root2:-none}"') || cp_out=""
  # shellcheck disable=SC2086  # split "root slot root2" into $1 $2 $3
  set -- $cp_out
  if [ -n "${1:-}" ] && [ "${3:-}" = "$1" ]; then
    setkv HELIOS_CHECKPOINT "$1"; ok "checkpoint $1 (slot $2), same on PublicNode and ChainSafe"
  elif [ -n "${1:-}" ]; then
    setkv HELIOS_CHECKPOINT "$1"; warn "checkpoint $1 (slot $2) from PublicNode only: the second source did not answer"
  else
    warn "could not fetch a checkpoint; .eth lookups need one. Run setup.sh again later"
  fi
fi

step "Local root certificate"
docker compose run --rm ca-init

step "Web login (MeshChat, Hyphanet pages)"
if [ -z "$(getkv UI_HASH)" ]; then
  sh set-ui-login.sh "$(id -un)" --random
else ok "login already set (user $(getkv UI_USER)); change it with: sh set-ui-login.sh <user>"; fi

step "Done"
cat <<EOF
Next:
  1. sudo sh systemd/install.sh      (starts everything, in order, now and at every boot)
  2. Point your devices' DNS at $LAN_IP (best: in your router's DHCP settings).
     Watch out for IPv6: if the router also hands out its own IPv6 DNS server,
     devices may bypass this machine. See README.md.
  3. Trust the local root certificate: http://ca.$LOCAL_DOMAIN/$(getkv CA_NAME)-root.crt
     (compare its SHA256 with the one printed above)
  4. Optional, for overlay networks: proxy setup script http://pac.$LOCAL_DOMAIN/proxy.pac
Pages: https://pihole.$LOCAL_DOMAIN  https://meshchat.$LOCAL_DOMAIN  http://frogfind.$LOCAL_DOMAIN ...
Web login: see ui-password.txt in this folder.
EOF
case ",$PROFILES," in *,search,*)
  echo "Search: https://search.$LOCAL_DOMAIN (also http:// for old browsers), YaCy admin https://yacy.$LOCAL_DOMAIN" ;;
esac
