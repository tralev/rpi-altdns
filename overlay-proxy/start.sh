#!/bin/bash
# Start both proxies; if either exits, stop so the container is restarted.
# privoxy's config = the image's file + one permit-access per LAN_CIDR range.
set -eu
: "${LAN_CIDR:?LAN_CIDR not set (home network range, e.g. 192.168.1.0/24)}"
conf=/tmp/privoxy.conf
cp /etc/privoxy/altdns.conf "$conf"
for net in $LAN_CIDR; do echo "permit-access $net" >> "$conf"; done
microsocks -q -i 0.0.0.0 -p 1080 &
privoxy --no-daemon "$conf" &
wait -n
exit 1
