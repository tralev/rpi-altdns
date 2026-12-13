#!/bin/sh
# The node key is made once and kept in /data (SD, tiny); the 400::/7
# address comes from it. Peers come from MYC_PEERS (compose.yaml).
# No link-local discovery (the pod has no LAN link anyway). The admin APIs
# stay on the pod's loopback, which the proxies cannot reach (see
# yggdrasil/start.sh).
set -eu
umask 077
# QUIC off: the pod has no IPv6 route, and Mycelium's dual-stack QUIC socket
# cannot reach IPv4 peers from here (ENETUNREACH). TCP peers only.
# shellcheck disable=SC2086  # MYC_PEERS is a space-separated list
exec mycelium --key-file /data/priv_key.bin --tun-name myc0 \
  --disable-peer-discovery --disable-quic --log-format logfmt \
  --peers ${MYC_PEERS}
