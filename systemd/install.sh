#!/bin/sh
# Installs one systemd service per altdns container, started in the order
# given by deps.conf. Run from anywhere: sudo sh <altdns folder>/systemd/install.sh
# The services run as the owner of the altdns folder (never root).
# Re-running it is safe (it rewrites the same files). Undo: uninstall.sh
#   sh systemd/install.sh --print   shows the service file it would install
set -eu
SRC=$(dirname "$(readlink -f "$0")")
DIR=$(dirname "$SRC")
RUNAS=$(stat -c %U "$DIR")
RGROUP=$(id -gn "$RUNAS")
RHOME=$(getent passwd "$RUNAS" | cut -d: -f6)
render() {
  sed -e "s|@USER@|$RUNAS|g" -e "s|@GROUP@|$RGROUP|g" -e "s|@HOME@|$RHOME|g" -e "s|@DIR@|$DIR|g" "$SRC/altdns@.service"
}
if [ "${1:-}" = --print ]; then render; exit 0; fi
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
[ "$RUNAS" != root ] || { echo "$DIR is owned by root; it must belong to the user who runs Docker (chown -R <user>: $DIR)" >&2; exit 1; }
id -nG "$RUNAS" | grep -qw docker || { echo "$RUNAS is not in the docker group: run phase1-system.sh first" >&2; exit 1; }
[ -f "$DIR/.env" ] || { echo "no $DIR/.env yet: run 'bash setup.sh' as $RUNAS first" >&2; exit 1; }
echo "Services will run as $RUNAS in $DIR"
U=/etc/systemd/system

render > "$U/altdns@.service"
chmod 644 "$U/altdns@.service"
chmod 755 "$SRC/wait-ready.sh"

# optional services (deps.conf "profile=<name>") are installed only when
# <name> is in COMPOSE_PROFILES in .env, e.g. COMPOSE_PROFILES=search
PROFILES=$(sed -n 's/^COMPOSE_PROFILES=//p' "$DIR/.env" | tail -n1 | tr -d "\"'" | tr ',' ' ')
enabled() { for p in $PROFILES; do [ "$p" = "$1" ] && return 0; done; return 1; }

# remove drop-ins from an earlier run, then write them again
rm -rf "$U"/altdns@*.service.d
WANTS=""
PODDIR=$(mktemp -d)
trap 'rm -rf "$PODDIR"' EXIT
while IFS=: read -r svc deps; do
  case "$svc" in ''|\#*) continue ;; esac
  svc=$(echo "$svc" | tr -d ' ')
  skip=0
  for dep in $deps; do
    [ "${dep#profile=}" != "$dep" ] && ! enabled "${dep#profile=}" && skip=1
  done
  if [ "$skip" = 1 ]; then
    # switched off: make sure an earlier install does not keep it running
    systemctl stop "altdns@$svc.service" 2>/dev/null || true
    echo "skipping $svc (profile not in COMPOSE_PROFILES)"; continue
  fi
  WANTS="$WANTS altdns@$svc.service"
  d="$U/altdns@$svc.service.d"
  mkdir -p "$d"
  READY=""
  {
    echo "[Unit]"
    for dep in $deps; do
      if [ "${dep#profile=}" != "$dep" ]; then
        :   # handled above
      elif [ "${dep#ready=}" != "$dep" ]; then
        READY=${dep#ready=}
      elif [ "$dep" = pod ] || [ "${dep#pod=}" != "$dep" ]; then
        # shares another container's network ("pod" = yggdrasil's):
        # start after it, stop and restart with it
        owner=yggdrasil
        [ "$dep" = pod ] || owner=${dep#pod=}
        echo "BindsTo=altdns@$owner.service"
        echo "After=altdns@$owner.service"
        printf ' altdns@%s.service' "$svc" >> "$PODDIR/$owner"
      else
        echo "Wants=altdns@$dep.service"
        echo "After=altdns@$dep.service"
      fi
    done
    if [ -n "$READY" ]; then
      echo "[Service]"
      echo "Environment=READY_TIMEOUT=$READY"
      echo "TimeoutStartSec=$((READY + 120))"
    fi
  } > "$d/deps.conf"
done < "$SRC/deps.conf"

# a pod owner brings its members back whenever it is (re)started
rm -f "$U"/altdns@*.service.d/pod.conf
for f in "$PODDIR"/*; do
  [ -e "$f" ] || continue
  owner=$(basename "$f")
  mkdir -p "$U/altdns@$owner.service.d"
  printf '[Unit]\nUpholds=%s\n' "$(cat "$f")" > "$U/altdns@$owner.service.d/pod.conf"
done

cat > "$U/altdns.target" <<EOF
[Unit]
Description=altdns containers (all)
Wants=docker.service
After=docker.service
Wants=$WANTS
# "systemctl start altdns.target" returns once every container is ready
After=$WANTS

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemd-analyze verify "$U/altdns.target" "$U/altdns@yggdrasil.service" "$U/altdns@session-router.service" 2>&1 \
  | grep -v -e 'docker.socket' || true

# Hand the running containers over to systemd: stop them (Docker's restart
# policy is "no" now), then start everything in order. DNS is down meanwhile.
echo "Stopping containers and starting them in order (about 2-3 minutes)..."
sudo -u "$RUNAS" -H sh -c "cd '$DIR' && docker compose stop -t 30" >/dev/null 2>&1 || true
systemctl enable altdns.target
systemctl start altdns.target
systemctl list-units --no-pager --plain 'altdns@*' | grep altdns@ | awk '{print $1, $3, $4}'
echo "Done. Failed units (should be none):"
systemctl --no-pager --plain list-units --state=failed 'altdns@*' | grep altdns@ || echo none
