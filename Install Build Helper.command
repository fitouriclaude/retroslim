#!/bin/bash
# Sets up the build helper: Claude can trigger builds with it and read build.log.
# The helper only builds in ~/RetroLauncherDev (macOS doesn't give background services access to the Desktop).
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
DEV="$HOME/RetroLauncherDev"
PLIST="$HOME/Library/LaunchAgents/local.retrolauncher.buildhelper.plist"

echo "Setting up the build helper …"
mkdir -p "$DEV/requests" "$HOME/Library/LaunchAgents"
rsync -a --delete --exclude build --exclude build.log "$SRC/" "$DEV/project/"

cat > "$DEV/auto-build.sh" <<'EOS'
#!/bin/bash
# Started by launchd as soon as a file named "build" appears in the requests folder.
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
DEV="$HOME/RetroLauncherDev"
[ -f "$DEV/requests/build" ] || exit 0
rm -f "$DEV/requests/build"
cd "$DEV/project" || exit 1
echo "running $(date '+%Y-%m-%d %H:%M:%S')" > "$DEV/build-status"
{
  ./scripts/build-app.sh &&
  ./build/RetroSlim.app/Contents/MacOS/RetroSlim --selftest &&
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
echo "Done. The build helper is active (working folder: $DEV)."
echo "To remove it: double-click “Remove Build Helper.command”."
read -n 1 -s -r -p "Press any key to close …"
