#!/bin/bash
# Baut build/RetroLauncher.app (Standard arm64, ad-hoc signiert). ARCH=x86_64 baut für Intel-Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)

if command -v python3 >/dev/null; then python3 scripts/gen-resources.py; fi

# Direkt mit swiftc kompilieren (umgeht SwiftPM, das bei manchen Command-Line-Tools-Installationen defekt ist).
SDK=$(xcrun --sdk macosx --show-sdk-path)
mkdir -p build/obj
find Sources -name '*.swift' -print0 | xargs -0 xcrun --sdk macosx swiftc \
  -O -parse-as-library -swift-version 5 \
  -target "${ARCH:-arm64}"-apple-macosx14.0 -sdk "$SDK" \
  -module-name RetroLauncher -module-cache-path build/obj/ModuleCache \
  -o build/obj/RetroLauncher

APP=build/RetroLauncher.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/obj/RetroLauncher "$APP/Contents/MacOS/RetroLauncher"
sed "s/__VERSION__/$VERSION/g" Support/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d Support/AppIcon.iconset ]; then
  iconutil -c icns Support/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc-Signatur (keine Apple-ID nötig). Apple Silicon führt nur signierte arm64-Binaries aus.
# Lokales Signierzertifikat einmalig anlegen (vom Nutzer freigegeben)
bash "$(dirname "$0")/setup-signing.sh" || echo "Hinweis: lokales Zertifikat konnte nicht angelegt werden – signiere ad hoc."
# Feste lokale Signatur (scripts/setup-signing.sh), sonst ad hoc.
# Mit fester Signatur fragt macOS nach einem Neubau nicht erneut nach Ordnerzugriff.
if security find-certificate -c "RetroLauncher Local" >/dev/null 2>&1 \
   && codesign --force --deep --sign "RetroLauncher Local" "$APP" 2>/dev/null; then
  echo "Signiert mit „RetroLauncher Local“"
else
  codesign --force --deep --sign - "$APP"
fi
xattr -cr "$APP" 2>/dev/null || true
echo "App gebaut: $APP"
