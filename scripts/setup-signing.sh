#!/bin/bash
# Creates a local, self-signed certificate “RetroLauncher Local” for signing, once.
# It lives only in this Mac's login keychain and is not marked as trusted anywhere.
# Purpose: macOS recognizes new builds as the same app and doesn't ask for folder access every time.
set -euo pipefail
NAME="RetroLauncher Local"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
  echo "Certificate “$NAME” already exists."
  exit 0
fi
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" >/dev/null 2>&1
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout pass:retrolauncher -name "$NAME" >/dev/null 2>&1
security import "$TMP/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P retrolauncher -T /usr/bin/codesign >/dev/null
echo "Certificate “$NAME” created."
