#!/bin/bash
# Verpackt build/RetroLauncher.app als DMG mit hdiutil.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)
APP=build/RetroLauncher.app
[ -d "$APP" ] || ./scripts/build-app.sh

STAGE=build/dmg
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "Support/Erst lesen.txt" "$STAGE/"

DMG="build/RetroLauncher-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "RetroLauncher" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
hdiutil verify "$DMG"
rm -rf "$STAGE"
echo "DMG erstellt: $DMG"
