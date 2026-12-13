#!/bin/sh
# Writes the Reticulum config on every start (so the peer list here is the
# source of truth), then runs MeshChat headless on MESHCHAT_LISTEN:8000
# (compose sets it to this container's address on the internal network
# altdns-ui, which only Caddy shares).
# This Reticulum instance is the home's transport node: phones and laptops
# running Sideband, MeshChat or NomadNet connect to it over TCP on port 4242
# (published on the host, home network only) and reach the wider network
# through it. lxmd (message store) shares this instance.
# /config (volume): MeshChat identity + message database.
# /config/.reticulum/storage is a tmpfs: path tables and caches stay in RAM.
set -eu
RNS_DIR=/config/.reticulum
mkdir -p "$RNS_DIR"
{
cat <<EOF
[reticulum]
  enable_transport = Yes
  share_instance = Yes
  rpc_key = ${RNS_RPC_KEY:?RNS_RPC_KEY not set (run setup.sh)}
  panic_on_interface_error = No

[logging]
  loglevel = 3

[interfaces]
  [[Home network]]
    type = TCPServerInterface
    enabled = yes
    listen_ip = 0.0.0.0
    listen_port = 4242

EOF
# RNS_PEERS: space-separated host:port list of public TCP entry points
for hp in ${RNS_PEERS}; do
  host=${hp%:*}; port=${hp##*:}
  cat <<EOF
  [[TCP ${host}]]
    type = TCPClientInterface
    enabled = yes
    target_host = ${host}
    target_port = ${port}

EOF
done
} > "$RNS_DIR/config"
exec /opt/venv/bin/python3 /app/meshchat.py --headless --host "${MESHCHAT_LISTEN:-127.0.0.1}" --port 8000 \
  --reticulum-config-dir "$RNS_DIR" --storage-dir /config/meshchat
