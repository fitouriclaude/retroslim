#!/bin/bash
# Builds build/RetroSlim.app (arm64 by default, ad-hoc signed). ARCH=x86_64 builds for Intel Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)

if command -v python3 >/dev/null; then python3 scripts/gen-resources.py; fi

# Private extras (Sources/RetroSlim/Private, gitignored) only in the owner's local build
EXTRA_FLAGS=""
if [ -d Sources/RetroSlim/Private ]; then EXTRA_FLAGS="-D PRIVATE_FEATURES"; fi

# App self-updates (Sparkle, MIT): linked when Vendor/Sparkle.framework is there (scripts/fetch-sparkle.sh).
# Without it the app builds too – Settings → Updates then says this copy can't update itself.
SPARKLE_FLAGS=""
if [ -d Vendor/Sparkle.framework ]; then
  SPARKLE_FLAGS="-F Vendor -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks"
fi

# Compile directly with swiftc (bypasses SwiftPM, which is broken in some Command Line Tools installs).
SDK=$(xcrun --sdk macosx --show-sdk-path)
mkdir -p build/obj
find Sources -name '*.swift' -print0 | xargs -0 xcrun --sdk macosx swiftc \
  -O -parse-as-library -swift-version 5 $EXTRA_FLAGS $SPARKLE_FLAGS \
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
if [ -d Vendor/Sparkle.framework ]; then
  mkdir -p "$APP/Contents/Frameworks"
  ditto Vendor/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
else
  # No updater in this copy: drop the feed so the app doesn't pretend it can update
  /usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$APP/Contents/Info.plist" 2>/dev/null || true
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d Support/AppIcon.iconset ]; then
  iconutil -c icns Support/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
fi

# Own system logos (white on transparent, e.g. the PC Engine “Speedline” wordmark) – used before any downloaded logo
if [ -d Support/Logos ]; then
  mkdir -p "$APP/Contents/Resources/logos"
  cp Support/Logos/*.png "$APP/Contents/Resources/logos/"
fi

# N64 core with the GLideN64 fix (for HD textures), built once with “Build N64 Core.command”
N64CORE="$HOME/RetroLauncherDev/n64core/mupen64plus_next_hd_libretro.dylib"
if [ -f "$N64CORE" ]; then
  mkdir -p "$APP/Contents/Resources/cores"
  cp "$N64CORE" "$APP/Contents/Resources/cores/"
  echo "N64-Core eingebunden"
else
  echo "Note: N64 core missing (N64 HD textures off) – run “Build N64 Core.command”."
fi

# Ad-hoc signature (no Apple ID needed). Apple Silicon only runs signed arm64 binaries.
# Create the local signing certificate once (approved by the user)
bash "$(dirname "$0")/setup-signing.sh" || echo "Note: local certificate could not be created – signing ad hoc."
# Fixed local signature (scripts/setup-signing.sh), otherwise ad hoc.
# With a fixed signature macOS doesn't ask for folder access again after a rebuild.
if security find-certificate -c "RetroLauncher Local" >/dev/null 2>&1 \
   && codesign --force --deep --sign "RetroLauncher Local" "$APP" 2>/dev/null; then
  echo "Signed with “RetroLauncher Local”"
else
  codesign --force --deep --sign - "$APP"
fi
xattr -cr "$APP" 2>/dev/null || true
echo "App gebaut: $APP"
