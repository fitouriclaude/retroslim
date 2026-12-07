#!/bin/bash
# Test launch for Claude: quits RetroSlim, starts the given build on the built-in Retina display
# (the external monitor stays free) with the 3D-box frame log on. Usage: scripts/test-launch.sh [path/to/RetroSlim.app]
APP="${1:-$HOME/RetroLauncherDev/project/build/RetroSlim.app}"
osascript -e 'tell application id "local.retrolauncher.app" to quit' >/dev/null 2>&1
while pgrep -x RetroSlim >/dev/null; do sleep 0.5; done
RETROSLIM_SCREEN=builtin RETROSLIM_FRAMELOG=1 nohup "$APP/Contents/MacOS/RetroSlim" >/dev/null 2>&1 &
echo "started $APP (frame log: \$TMPDIR/retroslim-frames.log)"
