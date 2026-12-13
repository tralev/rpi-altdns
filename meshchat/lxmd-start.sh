#!/bin/sh
# LXMF message store ("propagation node") for the home's devices: keeps
# messages for Sideband / MeshChat while they are offline.
# Runs in MeshChat's network namespace and uses MeshChat's Reticulum instance.
# No automatic peering and no syncs from other stores (from_static_only with
# no static peers): it holds only messages sent to it directly, capped at
# LXMD_STORAGE_MB, so the SD card sees little writing.
# /lxmd (volume): its identity and message store.
set -eu

# wait for MeshChat's shared Reticulum instance, so lxmd never starts a
# lonely instance of its own (it would have no interfaces)
i=0
until grep -q '@rns/default' /proc/net/unix 2>/dev/null; do
  i=$((i + 1))
  [ "$i" -le 90 ] || { echo "MeshChat's Reticulum instance did not appear" >&2; exit 1; }
  sleep 1
done

mkdir -p /lxmd/rns /lxmd/lxmd
cat > /lxmd/rns/config <<EOF
[reticulum]
  enable_transport = False
  share_instance = Yes
  rpc_key = ${RNS_RPC_KEY:?RNS_RPC_KEY not set (run setup.sh)}

[logging]
  loglevel = 3

[interfaces]
EOF
cat > /lxmd/lxmd/config <<EOF
[propagation]
  enable_node = yes
  node_name = ${LXMD_NAME:-altdns home}
  announce_interval = 360
  announce_at_start = yes
  autopeer = no
  from_static_only = True
  message_storage_limit = ${LXMD_STORAGE_MB:-64}

[lxmf]
  display_name = ${LXMD_NAME:-altdns home}
  announce_at_start = no

[logging]
  loglevel = 4
EOF
exec /opt/venv/bin/lxmd --rnsconfig /lxmd/rns --config /lxmd/lxmd
