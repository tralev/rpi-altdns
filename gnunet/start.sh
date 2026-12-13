#!/bin/sh
# GNUnet peer whose only job is GNS lookups, answered as plain DNS by
# gnunet-dns2gns on :5353. All state is in /data (a tmpfs): a fresh peer
# identity each start, nothing written to the SD card.
set -eu
mkdir -p /data/run
CONF=/data/gnunet.conf
cat > "$CONF" <<EOF
[PATHS]
GNUNET_HOME = /data
GNUNET_DATA_HOME = /data/share
GNUNET_CONFIG_HOME = /data
GNUNET_CACHE_HOME = /data/cache
GNUNET_RUNTIME_DIR = /data/run
GNUNET_USER_RUNTIME_DIR = /data/run

[arm]
GLOBAL_POSTFIX = -L ${GNUNET_LOGLEVEL:-WARNING}

[gns]
UNIX_MATCH_GID = NO

[dns2gns]
IMMEDIATE_START = YES
START_ON_DEMAND = YES
BIND_TO = 0.0.0.0
BIND_TO6 = ::
PORT = 5353
# names that are not GNS go to our own unbound
OPTIONS = -d ${DNS2GNS_UPSTREAM:-172.30.53.3}

[nat]
BEHIND_NAT = YES
ENABLE_UPNP = NO

# not needed for name lookups
[fs]
IMMEDIATE_START = NO
START_ON_DEMAND = NO
[rps]
IMMEDIATE_START = NO
[zonemaster]
IMMEDIATE_START = NO
[vpn]
IMMEDIATE_START = NO
START_ON_DEMAND = NO
[reclaim]
IMMEDIATE_START = NO
START_ON_DEMAND = NO
[rest]
IMMEDIATE_START = NO
START_ON_DEMAND = NO
[datastore]
QUOTA = 16 MB
[dhtcache]
QUOTA = 32 MB
EOF
gnunet-arm -c "$CONF" -s
echo "gnunet-arm started; dns2gns on :5353"
trap 'gnunet-arm -c "$CONF" -e; exit 0' TERM INT
# stay in the foreground while ARM is alive
while gnunet-arm -c "$CONF" -I >/dev/null 2>&1; do sleep 30 & wait $!; done
echo "gnunet-arm died" >&2
exit 1
