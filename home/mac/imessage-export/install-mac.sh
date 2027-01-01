#!/usr/bin/env bash
# Install the iMessage export LaunchAgent on the MacBook.
# Idempotent: safe to re-run. No sudo needed (per-user LaunchAgent).
# The chat-specific settings live in an untracked env file in the
# destination dir; this installer creates a template only if missing
# and never overwrites an existing one.
set -euo pipefail

DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

run() {
  if [ "$DRY_RUN" = 1 ]; then
    printf 'dry-run: %s\n' "$*"
  else
    "$@"
  fi
}

# Substitute __HOME__ in a plist template and install it.
install_plist() {
  local src="$1" dest="$2"
  if [ "$DRY_RUN" = 1 ]; then
    printf 'dry-run: install %s -> %s (with __HOME__=%s)\n' "$src" "$dest" "$HOME"
  else
    sed "s|__HOME__|$HOME|g" "$src" > "$dest"
    chmod 644 "$dest"
  fi
}

if [ "$(uname)" != "Darwin" ]; then
  echo "install-mac.sh is for the MacBook only" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST_DIR="$HOME/.config/casper-scripts"

run mkdir -p "$DEST_DIR" "$HOME/Library/LaunchAgents"
run install -m 755 "$SCRIPT_DIR/imessage-export.sh" "$DEST_DIR/imessage-export.sh"
run install -m 755 "$SCRIPT_DIR/imessage-export-stabilize.py" "$DEST_DIR/imessage-export-stabilize.py"
if [ "$DRY_RUN" = 1 ]; then
  if [ -f "$DEST_DIR/imessage-export.env" ]; then
    echo "dry-run: keep existing $DEST_DIR/imessage-export.env"
  else
    echo "dry-run: write template $DEST_DIR/imessage-export.env (mode 600)"
  fi
elif [ ! -f "$DEST_DIR/imessage-export.env" ]; then
  cat > "$DEST_DIR/imessage-export.env" <<'EOF'
# Private settings for imessage-export.sh (not tracked in dotfiles).
EXPORT_DIR="$HOME/imsg-export/chat"
CHAT_ID=""
NAS_PATH="/data/personal/chat-history/"
EOF
  chmod 600 "$DEST_DIR/imessage-export.env"
  echo "wrote template $DEST_DIR/imessage-export.env - fill in CHAT_ID before first run" >&2
fi
install_plist "$SCRIPT_DIR/com.casper.imessage-export.plist" \
  "$HOME/Library/LaunchAgents/com.casper.imessage-export.plist"
if [ "${DOTFILES_SKIP_LAUNCHCTL:-}" = 1 ]; then
  echo "skipping launchctl (DOTFILES_SKIP_LAUNCHCTL=1)"
else
  run launchctl bootout "gui/$(id -u)/com.casper.imessage-export" 2>/dev/null || true
  run launchctl bootstrap "gui/$(id -u)" \
    "$HOME/Library/LaunchAgents/com.casper.imessage-export.plist"
fi
echo "imessage-export installed: nightly export to NAS, incremental via content-hash names"
