#!/bin/bash
# Baut build/RetroSlim.app (Standard arm64, ad-hoc signiert). ARCH=x86_64 baut für Intel-Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)

if command -v python3 >/dev/null; then python3 scripts/gen-resources.py; fi

# Direkt mit swiftc kompilieren (umgeht SwiftPM, das bei manchen Command-Line-Tools-Installationen defekt ist).
SDK=$(xcrun --sdk macosx --show-sdk-path)
mkdir -p build/obj
find Sources -name '*.swift' -print0 | xargs -0 xcrun --sdk macosx swiftc \
  -O -parse-as-library -swift-version 5 \
  -Xfrontend -solver-expression-time-threshold=40 \
  -Xfrontend -warn-long-expression-type-checking=1500 \
  -Xfrontend -warn-long-function-bodies=3000 \
  -target "${ARCH:-arm64}"-apple-macosx14.0 -sdk "$SDK" \
  -module-name RetroSlim -module-cache-path build/obj/ModuleCache \
  -o build/obj/RetroSlim

APP=build/RetroSlim.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/obj/RetroSlim "$APP/Contents/MacOS/RetroSlim"
sed "s/__VERSION__/$VERSION/g" Support/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d Support/AppIcon.iconset ]; then
  iconutil -c icns Support/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
fi

# N64-Core mit GLideN64-Fix (für HD-Texturen), einmalig gebaut mit „N64-Core bauen.command“
N64CORE="$HOME/RetroLauncherDev/n64core/mupen64plus_next_hd_libretro.dylib"
if [ -f "$N64CORE" ]; then
  mkdir -p "$APP/Contents/Resources/cores"
  cp "$N64CORE" "$APP/Contents/Resources/cores/"
  echo "N64-Core eingebunden"
else
  echo "Hinweis: N64-Core fehlt (N64-HD-Texturen aus) – „N64-Core bauen.command“ ausführen."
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
