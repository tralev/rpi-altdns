#!/bin/sh
# YaCy for altdns. Every start re-applies the settings below, so the web UI
# cannot silently turn this into a public peer.
#   - private ("Robinson") index: no peer-to-peer index sharing, no remote
#     crawl jobs, no remote search, no UPnP, no self-update
#   - its own HTTP proxy is for itself only (127.0.0.1)
#   - only Caddy, SearXNG and the container itself may use the web server
#   - the crawler uses the overlay proxy (Privoxy in the yggdrasil pod) for
#     Yggdrasil/Mycelium addresses and overlay names; everything else directly
#   - YACY_STORE=ram keeps the index in RAM (tmpfs /ram, spares an SD card):
#     loaded from the volume at start, written back at a clean stop
# The crawl starts from /etc/yacy/seeds.txt (yacy/seeds.txt in the altdns
# folder) on the first start and again once a week.
set -u
APP=/opt/yacy
STORE=/store
MODE=${YACY_STORE:-disk}
case "$MODE" in
  disk) PARENT=$STORE ;;
  ram)  PARENT=/ram ;;
  *) echo "YACY_STORE must be disk or ram, not '$MODE'" >&2; exit 1 ;;
esac
: "${YACY_ADMIN_PW:?YACY_ADMIN_PW not set (run setup.sh)}"

if [ "$MODE" = ram ] && [ -d "$STORE/DATA" ]; then
  echo "loading the index from the volume into RAM..."
  rsync -a "$STORE/DATA/" "$PARENT/DATA/"
fi
CONF=$PARENT/DATA/SETTINGS/yacy.conf
mkdir -p "$(dirname "$CONF")"
touch "$CONF"

set_key() {  # replace "key=..." / "key = ..." or append it; value taken literally
  K="$1" V="$2" awk 'BEGIN{k=ENVIRON["K"]; v=ENVIRON["V"]; done=0}
    { split($0, a, "="); key=a[1]; gsub(/[ \t]+$/, "", key) }
    key==k && index($0,"=")>0 {print k "=" v; done=1; next} {print}
    END{if(!done) print k "=" v}' "$CONF" > "$CONF.tmp" && mv "$CONF.tmp" "$CONF"
}

# overlay names go through the proxy: ALFIS endings (from .env) and the
# Session/meshname ones; literal Yggdrasil (200::/7) and Mycelium (400::/7)
# addresses too. YaCy compares the whole host name with each pattern of
# remoteProxyNoProxy ("no proxy for these"), split at commas, so this is one
# pattern without commas: "every host that is NOT an overlay host".
OVERLAY_TLDS="$(echo "${ALFIS_TLDS:-ygg/anon}" | tr '/' '|')|loki|sesh|snode|meship|meshname"
NOPROXY="(?!\[?[2-5][0-9a-fA-F][0-9a-fA-F]:|.*\.($OVERLAY_TLDS)\.?\$).*"

HASH=$(java -cp "$APP/lib/yacycore.jar" net.yacy.cora.order.Digest -strfhex \
  "${YACY_ADMIN_USER:-admin}:YaCy:$YACY_ADMIN_PW" 2>/dev/null | head -n1)
[ -n "$HASH" ] || { echo "could not hash the admin password" >&2; exit 1; }

set_key port 8090
set_key server.https false
set_key upnp.enabled false
set_key browserPopUpTrigger false
set_key update.process manual
set_key network.unit.definition defaults/yacy.network.allip.unit
set_key allowDistributeIndex false
set_key allowDistributeIndexWhileCrawling false
set_key allowDistributeIndexWhileIndexing false
set_key allowReceiveIndex false
set_key crawlOrder false
set_key crawlResponse false
set_key seedUploadMethod none
set_key YaCyHop false
set_key isTransparentProxy false
set_key proxyClient '127\.0\.0\.1'
# plain addresses (Jetty's IP filter; loopback is always added): Caddy, SearXNG
set_key serverClient '172.30.54.4,172.30.54.28'
set_key adminRealm YaCy
set_key adminAccountUserName "${YACY_ADMIN_USER:-admin}"
set_key adminAccountBase64MD5 "MD5:$HASH"
set_key adminAccountForLocalhost true
set_key remoteProxyUse true
set_key remoteProxyUse4SSL true
set_key remoteProxyHost 172.30.53.20
set_key remoteProxyPort 8118
set_key remoteProxyNoProxy "$NOPROXY"
set_key search.verify false
set_key crawler.MaxActiveThreads 20
set_key resource.disk.used.autoregulate true
set_key resource.disk.used.max.steadystate "${YACY_DISK_MB:-4096}"
set_key resource.disk.used.max.overshot "$(( ${YACY_DISK_MB:-4096} * 3 / 2 ))"
chmod 600 "$CONF"
# Basic instead of Digest login (web.xml says both are supported): Caddy can
# send Basic, and Caddy only talks to YaCy inside this machine.
sed 's|<auth-method>DIGEST</auth-method>|<auth-method>BASIC</auth-method>|' \
  "$APP/defaults/web.xml" > "$PARENT/DATA/SETTINGS/web.xml"
grep -q '<auth-method>BASIC<' "$PARENT/DATA/SETTINGS/web.xml" \
  || { echo "could not switch YaCy to Basic login (web.xml changed?)" >&2; exit 1; }

save() {
  [ "$MODE" = ram ] || return 0
  echo "writing the index from RAM back to the volume..."
  rsync -a --delete --exclude LOG/ "$PARENT/DATA/" "$STORE/DATA/" && echo "saved."
}

seed() {  # start (or refresh) the crawl from seeds.txt, via YaCy's own API
  until curl -fsS -o /dev/null -m 5 http://127.0.0.1:8090/index.html 2>/dev/null; do sleep 5; done
  while :; do
    mark=$PARENT/DATA/altdns-seeded
    if [ ! -f "$mark" ] || [ -n "$(find "$mark" -mmin +10080 2>/dev/null)" ]; then
      grep -Ev '^[[:space:]]*(#|$)' /etc/yacy/seeds.txt 2>/dev/null | while read -r url _; do
        # only this exact host (range=domain alone also followed vitalik.eth
        # to the public gateway vitalik.eth.limo)
        site=$(printf '%s' "$url" | sed -E 's|^([a-z]+://[^/]+).*|\1|; s/[][\.*^$+?(){}|]/\\&/g')
        code=$(curl -s -o /dev/null -w '%{http_code}' -m 60 -G http://127.0.0.1:8090/Crawler_p.html \
          --data-urlencode "crawlingURL=$url" -d crawlingstart= -d crawlingMode=url \
          -d crawlingDepth="${YACY_CRAWL_DEPTH:-3}" -d range=wide --data-urlencode "mustmatch=$site(/.*)?" \
          -d recrawl=reload -d reloadIfOlderNumber=7 -d reloadIfOlderUnit=day \
          -d indexText=on -d indexMedia=off -d crawlingQ=on -d storeHTCache=off \
          -d crawlingDomMaxCheck=on -d crawlingDomMaxPages=2000 -d collection=altnet)
        echo "crawl start $url -> HTTP $code"
      done
      touch "$mark"
    fi
    sleep 21600
  done
}

cd "$APP" || exit 1
# Java started directly, as startYACY.sh does it (that script puts literal
# quote marks around the -startup path when it runs in the foreground)
java "-Xmx${YACY_HEAP:-1024m}" -server -Djava.awt.headless=true -Dfile.encoding=UTF-8 \
  -XX:MinHeapFreeRatio=60 -XX:MaxHeapFreeRatio=90 -Dsolr.directoryFactory=solr.MMapDirectoryFactory \
  -classpath ".:lib/*" net.yacy.yacy -startup "$PARENT" &
pid=$!
seed &
spid=$!
trap 'kill -TERM "$pid" 2>/dev/null' TERM INT
wait "$pid"; rc=$?
# a signal interrupts the first wait: wait again until Java has really ended
while kill -0 "$pid" 2>/dev/null; do wait "$pid"; rc=$?; done
kill "$spid" 2>/dev/null
save
exit "$rc"
