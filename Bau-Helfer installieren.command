#!/bin/bash
# Richtet den Bau-Helfer ein: Claude kann damit Builds auslösen und die build.log lesen.
# Der Helfer baut ausschließlich in ~/RetroLauncherDev (macOS erlaubt Hintergrunddiensten keinen Zugriff auf den Schreibtisch).
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
DEV="$HOME/RetroLauncherDev"
PLIST="$HOME/Library/LaunchAgents/local.retrolauncher.buildhelper.plist"

echo "Bau-Helfer wird eingerichtet …"
mkdir -p "$DEV/requests" "$HOME/Library/LaunchAgents"
rsync -a --delete --exclude build --exclude build.log "$SRC/" "$DEV/project/"

cat > "$DEV/auto-build.sh" <<'EOS'
#!/bin/bash
# Wird von launchd gestartet, sobald im Ordner requests eine Datei „build“ liegt.
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
DEV="$HOME/RetroLauncherDev"
[ -f "$DEV/requests/build" ] || exit 0
rm -f "$DEV/requests/build"
cd "$DEV/project" || exit 1
echo "running $(date '+%Y-%m-%d %H:%M:%S')" > "$DEV/build-status"
{
  ./scripts/build-app.sh &&
  ./build/RetroLauncher.app/Contents/MacOS/RetroLauncher --selftest &&
  ./scripts/make-dmg.sh &&
  rm -rf build/obj
} > "$DEV/build.log" 2>&1
code=$?
if [ $code -eq 0 ]; then state=success; else state=failed; fi
echo "$state $code $(date '+%Y-%m-%d %H:%M:%S')" > "$DEV/build-status"
EOS
chmod +x "$DEV/auto-build.sh"

cat > "$PLIST" <<EOP
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.retrolauncher.buildhelper</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$DEV/auto-build.sh</string></array>
  <key>WatchPaths</key><array><string>$DEV/requests</string></array>
  <key>StandardOutPath</key><string>$DEV/helper.log</string>
  <key>StandardErrorPath</key><string>$DEV/helper.log</string>
</dict>
</plist>
EOP
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "ready $(date '+%Y-%m-%d %H:%M:%S')" > "$DEV/build-status"
echo
echo "Fertig. Der Bau-Helfer ist aktiv (Arbeitsordner: $DEV)."
echo "Entfernen: Doppelklick auf „Bau-Helfer entfernen.command“."
read -n 1 -s -r -p "Taste drücken zum Schließen …"
