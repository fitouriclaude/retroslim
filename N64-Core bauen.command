#!/bin/bash
# Baut einmalig den N64-Core (Mupen64Plus-Next) mit dem GLideN64-Fix für macOS
# (libretro/mupen64plus-libretro-nx Pull Request #664). Ohne den Fix zeigt GLideN64
# auf dem Mac nur ein schwarzes Bild – GLideN64 ist aber nötig für N64-HD-Texturen.
# Ergebnis: ~/RetroLauncherDev/n64core/mupen64plus_next_hd_libretro.dylib (RetroSlim bindet ihn beim Bauen ein).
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
read -n 1 -s -r -p "Fertig – Taste drücken zum Schließen …"
