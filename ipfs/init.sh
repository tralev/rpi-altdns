#!/bin/sh
# Runs before every kubo start. The whole repo is in RAM (tmpfs), so this
# re-applies our settings on a fresh repo each time. Nothing is written to SD.
set -e
# admin API only inside the container; gateway for Caddy and web3-bridge
ipfs config Addresses.API /ip4/127.0.0.1/tcp/5001
ipfs config Addresses.Gateway /ip4/0.0.0.0/tcp/8080
# RAM cache: tmpfs is IPFS_CACHE_GB; garbage-collect above 3/4 of it
ipfs config Datastore.StorageMax "$(( ${IPFS_CACHE_GB:-4} * 768 ))MB"
ipfs config --json Datastore.GCPeriod '"1h"'
# fetch content but do not act as a DHT server or announce our blocks
ipfs config Routing.Type autoclient
ipfs config --json Provide.Enabled false 2>/dev/null || ipfs config Reprovider.Interval 0
# keep connections and memory modest on the Pi
ipfs config --json Swarm.ConnMgr.LowWater 50
ipfs config --json Swarm.ConnMgr.HighWater 150
ipfs config Swarm.ResourceMgr.MaxMemory 768MB
# https://ipfs.LOCAL_DOMAIN/ipfs/<cid> path gateway (no subdomains)
ipfs config --json Gateway.PublicGateways "{\"ipfs.${LOCAL_DOMAIN:?}\":{\"Paths\":[\"/ipfs\",\"/ipns\"],\"UseSubdomains\":false}}"
