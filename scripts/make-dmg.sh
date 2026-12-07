#!/bin/bash
# Packs build/RetroSlim.app as a DMG with hdiutil.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)
APP=build/RetroSlim.app
[ -d "$APP" ] || ./scripts/build-app.sh

STAGE=build/dmg
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
# Window in the app's look: background + icon spots (layout saved once by "DMG-Fenster einrichten.command")
if [ -f Support/dmg-background.png ] && [ -f Support/dmg-DS_Store ]; then
  mkdir -p "$STAGE/.background"
  cp Support/dmg-background.png "$STAGE/.background/background.png"
  cp Support/dmg-DS_Store "$STAGE/.DS_Store"
fi

DMG="build/RetroSlim-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "RetroSlim" -srcfolder "$STAGE" -ov -format ULMO "$DMG"
hdiutil verify "$DMG"
rm -rf "$STAGE"
echo "DMG created: $DMG"
