#!/bin/sh
# The node key is made once and kept in /data (SD, tiny). Everything else is
# re-applied on each start from YGG_PEERS, so editing peers = edit compose.
set -eu
KEYCONF=/data/yggdrasil.conf
if [ ! -s "$KEYCONF" ]; then
  echo "first start: generating node key"
  umask 077
  yggdrasil -genconf -json > "$KEYCONF"
fi
# shellcheck disable=SC2086  # YGG_PEERS is a space-separated list
peers=$(printf '%s\n' ${YGG_PEERS:-} | jq -R . | jq -s .)
umask 077
jq --argjson peers "$peers" '
  .Peers = $peers
  | .Listen = []
  | .MulticastInterfaces = []
  | .AdminListen = "unix:///run/yggdrasil.sock"
  | .IfName = "ygg0"
  | .NodeInfoPrivacy = true
  | .NodeInfo = {}
' "$KEYCONF" > /run/yggdrasil.conf
# Firewall for the whole pod.
# In: the proxy ports (1080, 8118) only from LAN_CIDR and the Docker network,
#   and no new connection at all from the overlays (ygg0, myc0, sr-tun0):
#   nothing in the pod serves them. Replies and ping pass.
# Out: the proxies (uid 10020) may reach overlay and public addresses only -
#   never this pod's own loopback services (Session Router and Mycelium
#   control APIs), the Docker network or the home network. Otherwise an
#   overlay name pointing at e.g. 127.0.0.1 or 172.30.53.25 would let a web
#   page reach those through the proxy. Only new connections are checked.
#   Allowed: Docker's DNS (127.0.0.11), Session Router's ranges.
: "${LAN_CIDR:?LAN_CIDR not set (home network range, e.g. 192.168.1.0/24)}"
lan=""
for n in $LAN_CIDR; do
  case "$n" in *:*) ;; *) lan="$lan$n, " ;; esac   # IPv4 ranges (the pod has no IPv6 link)
done
nft -f - <<EOF
table inet altdns_guard
delete table inet altdns_guard
table inet altdns_guard {
  chain in {
    type filter hook input priority 0; policy accept;
    ct state established,related accept
    iifname "lo" accept
    meta l4proto { 1, 58 } accept    # ICMP, ICMPv6 (numbers: no /etc/protocols here)
    iifname { "ygg0", "myc0", "sr-tun0" } drop
    tcp dport { 1080, 8118 } ip saddr { ${lan}172.30.53.0/24 } accept
    tcp dport { 1080, 8118 } reject with tcp reset
  }
  chain out {
    type filter hook output priority 0; policy accept;
    meta skuid != 10020 accept
    ct direction reply accept
    ip daddr 127.0.0.11 accept
    ip daddr 10.67.0.0/16 accept
    ip6 daddr fd2e:7365:7368::/64 accept
    ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 } reject
    ip6 daddr { ::1, ::ffff:0:0/96, fc00::/7, fe80::/10 } reject
  }
}
EOF
echo "pod firewall on (proxy clients: ${lan}172.30.53.0/24)"
echo "address: $(yggdrasil -useconffile /run/yggdrasil.conf -address)"
echo "subnet:  $(yggdrasil -useconffile /run/yggdrasil.conf -subnet)"
exec yggdrasil -useconffile /run/yggdrasil.conf
