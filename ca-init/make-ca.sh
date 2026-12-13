#!/bin/sh
# Creates the local root CA once. Safe to re-run: never overwrites.
# The root may only vouch for LOCAL_DOMAIN and names under it
# (X.509 name constraint), so it cannot be used to impersonate other sites.
set -eu
: "${LOCAL_DOMAIN:?LOCAL_DOMAIN not set}"
CA_NAME=${CA_NAME:-altdns}
case "$CA_NAME" in *[!A-Za-z0-9._-]*) echo "CA_NAME: letters, digits . _ - only" >&2; exit 1;; esac
D=/ca
umask 077

if [ -f "$D/root.crt" ]; then
  echo "CA already exists, keeping it."
else
  cat > /tmp/ca.cnf <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = v3
[dn]
CN = $CA_NAME local root CA
O = $CA_NAME
[v3]
basicConstraints = critical, CA:true, pathlen:1
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
nameConstraints = critical, permitted;DNS:$LOCAL_DOMAIN
EOF
  openssl ecparam -name prime256v1 -genkey -noout -out "$D/root.key"
  openssl req -new -x509 -sha256 -days 3650 -key "$D/root.key" \
    -config /tmp/ca.cnf -out "$D/root.crt"
  echo "CA created."
fi

mkdir -p "$D/public"
cp "$D/root.crt" "$D/public/$CA_NAME-root.crt"
chmod 755 "$D" "$D/public"
chmod 644 "$D/root.crt" "$D/public/$CA_NAME-root.crt"
chmod 600 "$D/root.key"

openssl x509 -in "$D/root.crt" -noout -subject -enddate
openssl x509 -in "$D/root.crt" -noout -ext nameConstraints,basicConstraints
echo "Download: http://ca.$LOCAL_DOMAIN/$CA_NAME-root.crt"
echo "File SHA256 (compare with certutil -hashfile ... SHA256 on Windows):"
sha256sum "$D/public/$CA_NAME-root.crt" | cut -d' ' -f1
