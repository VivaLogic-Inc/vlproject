#!/usr/bin/env bash
# Installs the nightly backup as a launchd agent for the current user.
set -euo pipefail

KIT_DIR="$(cd "$(dirname "$0")" && pwd)"
LABEL="com.vivalogic.vlproject-backup"
TARGET="$HOME/Library/LaunchAgents/$LABEL.plist"

mkdir -p "$HOME/Library/LaunchAgents"
sed "s#__KIT_DIR__#$KIT_DIR#g" "$KIT_DIR/$LABEL.plist" > "$TARGET"
chmod +x "$KIT_DIR/backup.sh"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$TARGET"

echo "Installed $TARGET (runs nightly at 02:30)."
echo "Run one now with: launchctl kickstart gui/$(id -u)/$LABEL ; then check $KIT_DIR/backup.log"
