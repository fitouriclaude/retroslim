#!/bin/bash
# Einmalig: Finder richtet das DMG-Fenster im App-Design ein (Hintergrund, Symbol-Positionen).
# Das Layout wird als Support/dmg-DS_Store gespeichert – jeder weitere Build nutzt es automatisch.
cd "$(dirname "$0")"
set -e
APP=build/RetroSlim.app
if [ ! -d "$APP" ]; then echo "build/RetroSlim.app fehlt – erst bauen."; read -n1; exit 1; fi
WORK=$(mktemp -d)
mkdir -p "$WORK/stage/.background"
cp -R "$APP" "$WORK/stage/"
ln -s /Applications "$WORK/stage/Applications"
cp Support/dmg-background.png "$WORK/stage/.background/background.png"
hdiutil detach /Volumes/RetroSlim -quiet 2>/dev/null || true
hdiutil create -volname RetroSlim -srcfolder "$WORK/stage" -fs HFS+ -format UDRW -ov "$WORK/rw.dmg" >/dev/null
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$WORK/rw.dmg" | awk '/Apple_HFS/{print $1}')
echo "Finder richtet das Fenster ein …"
osascript <<'OSA'
tell application "Finder"
  tell disk "RetroSlim"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 568}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.png"
    set position of item "RetroSlim.app" of container window to {180, 190}
    set position of item "Applications" of container window to {480, 190}
    update without registering applications
    delay 1
    close
    open
    delay 1
    close
  end tell
end tell
OSA
sync; sleep 2
cp "/Volumes/RetroSlim/.DS_Store" Support/dmg-DS_Store
hdiutil detach "$DEV" -quiet
rm -rf "$WORK"
echo "Layout gespeichert. Baue das DMG neu …"
./scripts/make-dmg.sh >/dev/null
open "build/RetroSlim-$(cat VERSION).dmg"
echo "✅ Fertig – das DMG-Fenster ist jetzt offen. Fenster kann zu."
