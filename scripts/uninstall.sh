#!/usr/bin/env bash
set -euo pipefail

PLIST="$HOME/Library/LaunchAgents/com.tinwritescode.barhub.plist"
DOMAIN="gui/$(id -u)"

launchctl bootout "$DOMAIN" "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
echo "Stopped and unloaded BarHub LaunchAgent."
echo "State and config left in ~/.local/state/barhub and ~/.config/barhub."
