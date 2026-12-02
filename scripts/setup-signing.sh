#!/bin/bash
# Legt einmalig ein lokales, selbst signiertes Zertifikat „RetroLauncher Local“ zum Signieren an.
# Es liegt nur im Anmelde-Schlüsselbund dieses Macs und wird nirgends als vertrauenswürdig eingetragen.
# Nutzen: macOS erkennt neu gebaute Versionen als dieselbe App und fragt nicht jedes Mal nach Ordnerzugriff.
set -euo pipefail
NAME="RetroLauncher Local"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
  echo "Zertifikat „$NAME“ ist schon vorhanden."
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
echo "Zertifikat „$NAME“ angelegt."
