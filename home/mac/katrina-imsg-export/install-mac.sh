#!/usr/bin/env bash
# Install the Katrina iMessage export LaunchAgent on the MacBook.
# Idempotent: safe to re-run. No sudo needed (per-user LaunchAgent).
set -euo pipefail

if [ "$(uname)" != "Darwin" ]; then
  echo "install-mac.sh is for the MacBook only" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST_DIR="$HOME/.config/casper-scripts"

mkdir -p "$DEST_DIR" "$HOME/Library/LaunchAgents"
install -m 755 "$SCRIPT_DIR/katrina-imsg-export.sh" "$DEST_DIR/katrina-imsg-export.sh"
install -m 755 "$SCRIPT_DIR/katrina-stabilize.py" "$DEST_DIR/katrina-stabilize.py"
install -m 644 "$SCRIPT_DIR/com.casper.katrina-imsg-export.plist" \
  "$HOME/Library/LaunchAgents/com.casper.katrina-imsg-export.plist"
launchctl bootout "gui/$(id -u)/com.casper.katrina-imsg-export" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" \
  "$HOME/Library/LaunchAgents/com.casper.katrina-imsg-export.plist"
echo "katrina-imsg-export installed: nightly export to NAS, incremental via content-hash names"
