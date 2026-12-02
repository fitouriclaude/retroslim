#!/bin/bash
# Entfernt den Bau-Helfer und seinen Arbeitsordner.
PLIST="$HOME/Library/LaunchAgents/local.retrolauncher.buildhelper.plist"
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$HOME/RetroLauncherDev"
echo "Bau-Helfer entfernt."
read -n 1 -s -r -p "Taste drücken zum Schließen …"
