#!/bin/sh
# Writes /etc/unbound/opennic.conf at image build time: one forward-zone per
# OpenNIC ending, sent to European OpenNIC resolvers (plain DNS on port 53).
# Only these endings go to OpenNIC; everything else stays on Quad9.
# Checked 2026-12-11. Emercoin .emc/.lib/.coin/.bazar are no longer served
# by OpenNIC; .free is now an ICANN ending, so it is left out.
set -eu
TLDS="bbs chan cyb dyn epic geek gopher indy libre neo null o oss oz parody pirate fur"
SERVERS="91.190.185.43 194.36.144.87 95.216.99.249 37.230.128.111 185.132.43.64 80.153.146.105"
out=/etc/unbound/opennic.conf
: > "$out"
for t in $TLDS; do
  printf 'forward-zone:\n    name: "%s."\n' "$t" >> "$out"
  for s in $SERVERS; do printf '    forward-addr: %s\n' "$s" >> "$out"; done
done
