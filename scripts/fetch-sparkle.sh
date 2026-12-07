#!/bin/bash
# Fetches the pinned Sparkle framework (app self-updates) into Vendor/ – only needed once per checkout.
# The Mac build already has it; CI and fresh clones run this before build-app.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=2.10.1
SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
[ -d Vendor/Sparkle.framework ] && { echo "Sparkle already in Vendor/"; exit 0; }
TMP=$(mktemp -d)
curl -fsSL -o "$TMP/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz"
echo "$SHA256  $TMP/sparkle.tar.xz" | shasum -a 256 -c -
mkdir -p "$TMP/x" Vendor
tar -xf "$TMP/sparkle.tar.xz" -C "$TMP/x"
ditto "$TMP/x/Sparkle.framework" Vendor/Sparkle.framework
cp "$TMP/x/LICENSE" Vendor/Sparkle-LICENSE
rm -rf "$TMP"
echo "Sparkle $VERSION ready"
