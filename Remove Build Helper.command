#!/bin/bash
# Removes the build helper and its working folder.
PLIST="$HOME/Library/LaunchAgents/local.retrolauncher.buildhelper.plist"
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$HOME/RetroLauncherDev"
echo "Build helper removed."
read -n 1 -s -r -p "Press any key to close …"
