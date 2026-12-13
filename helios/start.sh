#!/bin/sh
# Start Helios. On the very first start (empty /data) it is given the
# initial checkpoint from HELIOS_CHECKPOINT; after that Helios keeps its own
# newer finalized checkpoint in /data and that is used instead.
set -eu
set -- helios ethereum --network mainnet \
  --execution-rpc "${EXECUTION_RPC}" \
  --consensus-rpc "${CONSENSUS_RPC}" \
  --rpc-bind-ip 0.0.0.0 --rpc-port 8545 \
  --data-dir /data
if [ -z "$(ls -A /data 2>/dev/null)" ] && [ -n "${HELIOS_CHECKPOINT:-}" ]; then
  echo "first start: using initial checkpoint ${HELIOS_CHECKPOINT}"
  set -- "$@" --checkpoint "${HELIOS_CHECKPOINT}"
fi
exec "$@"
