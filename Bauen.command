#!/bin/bash
# Doppelklick: baut RetroSlim, führt den Selbsttest aus und erstellt das DMG.
cd "$(dirname "$0")"
rm -f build.log
{
  set -e
  command -v swiftc >/dev/null || { echo "Swift fehlt. Einmalig im Terminal ausführen: xcode-select --install"; exit 1; }
  ./scripts/build-app.sh
  echo
  ./build/RetroSlim.app/Contents/MacOS/RetroSlim --selftest
  echo
  ./scripts/make-dmg.sh
  rm -rf build/obj
  echo
  echo "Fertig: $(pwd)/build/RetroSlim-$(cat VERSION).dmg"
  open build
} 2>&1 | tee build.log
echo
read -n 1 -s -r -p "Taste drücken zum Schließen …"
