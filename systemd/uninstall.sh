#!/bin/sh
# Removes the altdns systemd services. Containers keep running.
# Afterwards set "restart: unless-stopped" back in compose.yaml and run
# "docker compose up -d" so Docker restarts them after a reboot again.
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
U=/etc/systemd/system
# for this removal only: stopping a unit must not stop its container
mkdir -p /run/systemd/system/altdns@.service.d
printf '[Service]\nExecStop=\nExecStop=/bin/true\nRestart=no\n' > /run/systemd/system/altdns@.service.d/zz-keep.conf
systemctl daemon-reload
systemctl disable altdns.target || true
systemctl stop altdns.target 'altdns@*' || true
rm -rf "$U/altdns.target" "$U/altdns@.service" "$U"/altdns@*.service.d /run/systemd/system/altdns@.service.d
systemctl daemon-reload
systemctl reset-failed 'altdns@*' 2>/dev/null || true
echo "Removed. Containers still running:"
docker ps --format '{{.Names}}' | sort | tr '\n' ' '; echo
