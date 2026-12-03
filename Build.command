#!/bin/bash
# Double-click: builds RetroSlim, runs the self-test and creates the DMG.
cd "$(dirname "$0")"
rm -f build.log
{
  set -e
  command -v swiftc >/dev/null || { echo "Swift is missing. Run once in Terminal: xcode-select --install"; exit 1; }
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
read -n 1 -s -r -p "Press any key to close …"
