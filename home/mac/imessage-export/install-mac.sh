#!/usr/bin/env bash
# Install the iMessage export LaunchAgent on the MacBook.
# Idempotent: safe to re-run. No sudo needed (per-user LaunchAgent).
# The chat-specific settings live in an untracked env file in the
# destination dir; this installer creates a template only if missing
# and never overwrites an existing one.
set -euo pipefail

if [ "$(uname)" != "Darwin" ]; then
  echo "install-mac.sh is for the MacBook only" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST_DIR="$HOME/.config/casper-scripts"

mkdir -p "$DEST_DIR" "$HOME/Library/LaunchAgents"
install -m 755 "$SCRIPT_DIR/imessage-export.sh" "$DEST_DIR/imessage-export.sh"
install -m 755 "$SCRIPT_DIR/imessage-export-stabilize.py" "$DEST_DIR/imessage-export-stabilize.py"
if [ ! -f "$DEST_DIR/imessage-export.env" ]; then
  cat > "$DEST_DIR/imessage-export.env" <<'EOF'
# Private settings for imessage-export.sh (not tracked in dotfiles).
EXPORT_DIR="$HOME/imsg-export/chat"
CHAT_ID=""
NAS_PATH="/data/personal/chat-history/"
EOF
  chmod 600 "$DEST_DIR/imessage-export.env"
  echo "wrote template $DEST_DIR/imessage-export.env - fill in CHAT_ID before first run" >&2
fi
install -m 644 "$SCRIPT_DIR/com.casper.imessage-export.plist" \
  "$HOME/Library/LaunchAgents/com.casper.imessage-export.plist"
launchctl bootout "gui/$(id -u)/com.casper.imessage-export" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" \
  "$HOME/Library/LaunchAgents/com.casper.imessage-export.plist"
echo "imessage-export installed: nightly export to NAS, incremental via content-hash names"
