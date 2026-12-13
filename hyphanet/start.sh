#!/bin/sh
# Hyphanet node, headless. /data (volume) keeps the node identity and
# freenet.ini; the datastore and client cache live in the Java heap
# (storeType=ram), and temp/log/download dirs are tmpfs mounts.
# Hyphanet rewrites freenet.ini on shutdown, so our settings are re-applied
# on every start.
set -eu
cd /data
J=/opt/hyphanet
INI=freenet.ini
[ -f "$INI" ] || echo "End" > "$INI"
# opennet bootstrap list (Hyphanet refreshes it itself once connected)
[ -s seednodes.fref ] || cp "$J/seednodes.fref" seednodes.fref

set_key() {  # set_key key value
  grep -v "^$1=" "$INI" | grep -v '^End$' > "$INI.new" || true
  echo "$1=$2" >> "$INI.new"
  echo "End" >> "$INI.new"
  mv "$INI.new" "$INI"
}
# web UI: only on the internal altdns-ui network, and only for Caddy
UI_CLIENT=${HYPHANET_UI_CLIENT:-127.0.0.1}
set_key fproxy.bindTo "${HYPHANET_UI_LISTEN:-127.0.0.1}"
set_key fproxy.allowedHosts "127.0.0.1,$UI_CLIENT"
set_key fproxy.allowedHostsFullAccess "127.0.0.1,$UI_CLIENT"
set_key fproxy.hasCompletedWizard true
# opennet (connect to strangers) needs network threat level NORMAL
set_key security-levels.networkThreatLevel NORMAL
set_key node.opennet.enabled true
set_key node.opennet.acceptSeedConnections false
# store and cache in RAM
set_key node.storeType ram
set_key node.storeSize "${HYPHANET_STORE_BYTES:-1073741824}"
set_key node.storePreallocate false
set_key node.clientCacheType ram
set_key node.clientCacheSize 67108864
set_key node.slashdotCacheSize 16777216
# bandwidth (bytes/s): 128 KiB/s up, unlimited down
set_key node.outputBandwidthLimit "${HYPHANET_OUT_BPS:-131072}"
set_key node.inputBandwidthLimit -1
set_key node.updater.autoupdate false
set_key logger.priority ERROR
set_key node.install.persistentTempDir /tmpfs/persistent-temp
set_key node.install.tempDir /tmpfs/temp
set_key node.downloadsDir /tmpfs/downloads
set_key node.install.storeDir /tmpfs/datastore
mkdir -p /tmpfs/persistent-temp /tmpfs/temp /tmpfs/downloads /tmpfs/datastore /tmpfs/tmp /tmpfs/logs
ln -sfn /tmpfs/logs logs

exec java "-Xmx${HYPHANET_HEAP:-1792m}" -Xss512k \
  -Dnetworkaddress.cache.ttl=0 -Dnetworkaddress.cache.negative.ttl=0 \
  -Djava.io.tmpdir=/tmpfs/tmp -Djna.boot.library.path=$J/lib -Djna.nounpack=true \
  --add-opens=java.base/java.lang=ALL-UNNAMED --add-opens=java.base/java.util=ALL-UNNAMED \
  --add-opens=java.base/java.io=ALL-UNNAMED \
  -cp $J/freenet.jar:$J/freenet-ext.jar:$J/bcprov-jdk15on-1.59.jar:$J/jna-4.5.2.jar:$J/jna-platform-4.5.2.jar:$J/pebble-3.1.5.jar:$J/unbescape-1.1.6.RELEASE.jar:$J/slf4j-api-1.7.25.jar:$J/wrapper.jar \
  freenet.node.NodeStarter "$INI"
