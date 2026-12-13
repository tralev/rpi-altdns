#!/usr/bin/env bash
# altdns - phase 1: system preparation for the Pi-hole + alt-namespace stack.
#
# Run on the Pi:   sudo bash ~/altdns/phase1-system.sh
#
# What it does (safe to re-run):
#   1. Installs Docker Engine, Compose and Buildx from the Pi's own Debian
#      repository (packages docker.io, docker-compose, docker-buildx).
#      No third-party repository or key is added.
#   2. Sends container logs to journald, and keeps journald in RAM (128 MB cap)
#      so logs do not wear the SD card. Logs are lost on reboot.
#   3. Adds the invoking user to the "docker" group (root-equivalent access to
#      Docker) so the stack can be managed without sudo afterwards.
#
# What it does NOT do: change networking, DNS, the firewall, fstab, kernel
# settings (sysctl), or reboot.
set -euo pipefail

# the user who ran sudo; ALTDNS_USER=<name> to choose another one
readonly TARGET_USER="${ALTDNS_USER:-${SUDO_USER:-}}"

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || die 'run with sudo: sudo bash ~/altdns/phase1-system.sh'
# shellcheck disable=SC1091
. /etc/os-release
[[ "${ID:-}" == debian && "${VERSION_CODENAME:-}" == trixie ]] || die "expected Debian 13 (trixie), got ${PRETTY_NAME:-unknown}"
case "$(dpkg --print-architecture)" in arm64|amd64) ;; *) die "expected arm64 or amd64, got $(dpkg --print-architecture)" ;; esac
[[ -n "$TARGET_USER" && "$TARGET_USER" != root ]] \
  || die 'run it with sudo from your normal user account (or set ALTDNS_USER=<user>)'
id "$TARGET_USER" >/dev/null 2>&1 || die "user $TARGET_USER does not exist"

# --- 1. Docker from the Debian repository -------------------------------------
log 'Installing Docker, Compose and Buildx from the Debian repository'
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose docker-buildx

# --- 2. Logs in RAM -----------------------------------------------------------
log 'Configuring Docker to log to journald'
install -d -m 0755 /etc/docker
cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "journald",
  "live-restore": true
}
EOF

log 'Keeping the systemd journal in RAM (128 MB cap)'
install -d -m 0755 /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/90-altdns-ram.conf <<'EOF'
# altdns: keep logs in RAM to spare the SD card. Logs are lost on reboot.
[Journal]
Storage=volatile
RuntimeMaxUse=128M
EOF
systemctl restart systemd-journald

# --- 3. Docker service and group ---------------------------------------------
log 'Enabling Docker'
systemctl enable containerd docker >/dev/null
systemctl restart docker

log "Adding $TARGET_USER to the docker group"
usermod -aG docker "$TARGET_USER"

# --- Summary -------------------------------------------------------------------
log 'Done'
docker --version
docker compose version 2>/dev/null || docker-compose version || true
docker buildx version 2>/dev/null || true
printf '  log driver: %s\n' "$(docker info --format '{{.LoggingDriver}}')"
printf '  journal:    %s\n' "$(journalctl --header 2>/dev/null | awk -F': ' '/File path/ {print $2; exit}')"
printf '\nLog out and in again: then %s can use docker without sudo.\n' "$TARGET_USER"
printf 'Next, as %s (not root): bash setup.sh\n' "$TARGET_USER"
