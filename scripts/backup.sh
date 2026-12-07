#!/bin/bash
# Source backup with rotation: keeps the newest 5 in ~/Desktop/Retro-Emulator/Backups.
# When 5 exist, the oldest file is renamed and overwritten with the new backup (nothing is deleted).
set -e
cd "$(dirname "$0")/.."
DIR="$HOME/Desktop/Retro-Emulator/Backups"
KEEP=5
mkdir -p "$DIR"
# Seconds in the name: two threads backing up in the same minute never replace each other's backup
NEW="$DIR/src-$(date +%Y%m%d-%H%M%S).tgz"
while [ -e "$NEW" ]; do sleep 1; NEW="$DIR/src-$(date +%Y%m%d-%H%M%S).tgz"; done
COUNT=$(ls -1 "$DIR"/src-*.tgz 2>/dev/null | wc -l | tr -d ' ')
if [ "$COUNT" -ge "$KEEP" ]; then
  OLDEST=$(ls -1 "$DIR"/src-*.tgz | sort | head -1)
  [ "$OLDEST" != "$NEW" ] && mv "$OLDEST" "$NEW"
fi
tar czf "$NEW.part" --exclude=build --exclude=.DS_Store .
mv -f "$NEW.part" "$NEW"
echo "backup: $(basename "$NEW") ($(ls -1 "$DIR"/src-*.tgz | wc -l | tr -d ' ') kept)"
