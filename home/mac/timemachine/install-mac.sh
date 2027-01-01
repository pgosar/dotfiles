#!/usr/bin/env bash
# Install the Time Machine keep-two pruner and the hourly watchdog
# on the MacBook.
# Idempotent: safe to re-run. Needs passwordless sudo or an admin prompt.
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

run sudo install -m 755 "$SCRIPT_DIR/tm-keep-two.sh" /usr/local/bin/tm-keep-two.sh
run sudo install -m 644 -o root -g wheel "$SCRIPT_DIR/com.casper.tm-keep-two.plist" /Library/LaunchDaemons/com.casper.tm-keep-two.plist
if [ "${DOTFILES_SKIP_LAUNCHCTL:-}" = 1 ]; then
  echo "skipping launchctl (DOTFILES_SKIP_LAUNCHCTL=1)"
else
  run sudo launchctl bootout system/com.casper.tm-keep-two 2>/dev/null || true
  run sudo launchctl bootstrap system /Library/LaunchDaemons/com.casper.tm-keep-two.plist
fi
echo "tm-keep-two installed: keeps the newest backup plus the newest one at least a week old, checked daily at 04:30"

# The watchdog runs as the user (LaunchAgent) so it can SSH to the NAS
# with the user's key and alert through nas-tm-alert there.
run sudo install -m 755 "$SCRIPT_DIR/tm-watchdog.sh" /usr/local/bin/tm-watchdog.sh
run mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
install_plist "$SCRIPT_DIR/com.casper.tm-watchdog.plist" "$HOME/Library/LaunchAgents/com.casper.tm-watchdog.plist"
if [ "${DOTFILES_SKIP_LAUNCHCTL:-}" = 1 ]; then
  echo "skipping launchctl (DOTFILES_SKIP_LAUNCHCTL=1)"
else
  run launchctl bootout "gui/$(id -u)/com.casper.tm-watchdog" 2>/dev/null || true
  run launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.casper.tm-watchdog.plist"
fi
echo "tm-watchdog installed: hourly checks for empty or stale backups and pruning failures, alerting through the NAS"
