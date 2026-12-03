#!/bin/bash
# Builds the N64 core (Mupen64Plus-Next) once, with the GLideN64 fix for macOS
# (libretro/mupen64plus-libretro-nx pull request #664). Without the fix GLideN64
# shows only a black screen on the Mac – but GLideN64 is needed for N64 HD textures.
# Result: ~/RetroLauncherDev/n64core/mupen64plus_next_hd_libretro.dylib (RetroSlim bundles it when building).
OUT="$HOME/RetroLauncherDev/n64core"
mkdir -p "$OUT" && cd "$OUT" || exit 1
{
  echo "start $(date '+%H:%M:%S')"
  rm -rf src
  git clone --depth 1 -b develop https://github.com/libretro/mupen64plus-libretro-nx src &&
  cd src &&
  git fetch --depth 5 origin pull/664/head:pr664 &&
  git checkout -f pr664 &&
  git log --oneline -2 &&
  make -j"$(sysctl -n hw.ncpu)" platform=osx arch=arm64 &&
  cp mupen64plus_next_libretro.dylib "$OUT/mupen64plus_next_hd_libretro.dylib" &&
  echo "FERTIG $(date '+%H:%M:%S')"
} 2>&1 | tee "$OUT/build.log" | tail -25
echo
read -n 1 -s -r -p "Done – press any key to close …"
