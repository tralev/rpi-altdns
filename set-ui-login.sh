#!/bin/sh
# Set the login for the password-protected web pages (MeshChat, Hyphanet, ...).
#   sh set-ui-login.sh <username>            -> asks for a new password (typed twice, hidden)
#   sh set-ui-login.sh <username> --random   -> generates a random password
# The plain password is kept only in ui-password.txt in this folder (mode 600).
set -eu
cd "$(dirname "$0")"
USER_NAME=${1:?usage: set-ui-login.sh <username> [--random]}
case "$USER_NAME" in *[!A-Za-z0-9._-]*) echo "username: letters, digits . _ - only" >&2; exit 1;; esac

if [ "${2:-}" = "--random" ]; then
  PW=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)
else
  trap 'stty echo 2>/dev/null' EXIT INT TERM   # typing is visible again even after Ctrl-C
  stty -echo; printf 'New password: '; read -r PW; printf '\nAgain: '; read -r PW2; stty echo; echo
  [ "$PW" = "$PW2" ] || { echo "passwords differ" >&2; exit 1; }
  [ ${#PW} -ge 12 ] || { echo "use at least 12 characters" >&2; exit 1; }
fi

# hashed with the caddy image itself, so this works whether caddy runs or not;
# the password goes in on stdin, so it never shows in the process list
HASH=$(printf '%s\n' "$PW" | docker run -i --rm --network none altdns/caddy:local caddy hash-password | tr -d '\r\n')
# shellcheck disable=SC2016  # '$2' is the literal start of a bcrypt hash
case "$HASH" in '$2'*) ;; *) echo "hashing failed" >&2; exit 1;; esac

umask 077
grep -v -e '^UI_USER=' -e '^UI_HASH=' .env > .env.new || true
printf "UI_USER=%s\nUI_HASH='%s'\n" "$USER_NAME" "$HASH" >> .env.new
mv .env.new .env
printf 'user: %s\npassword: %s\n' "$USER_NAME" "$PW" > ui-password.txt
chmod 600 ui-password.txt .env

# apply it now if caddy is running (the systemd service picks up the new container)
if [ -n "$(docker ps -q --filter name='^caddy$')" ]; then docker compose up -d caddy >/dev/null; fi
echo "Login set to user '$USER_NAME'. Password is in $(pwd)/ui-password.txt"
