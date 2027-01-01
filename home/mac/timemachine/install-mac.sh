#!/usr/bin/env bash
# Install the Time Machine keep-two pruner and the hourly watchdog
# on the MacBook.
# Idempotent: safe to re-run. Needs passwordless sudo or an admin prompt.
set -euo pipefail

if [ "$(uname)" != "Darwin" ]; then
  echo "install-mac.sh is for the MacBook only" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

sudo install -m 755 "$SCRIPT_DIR/tm-keep-two.sh" /usr/local/bin/tm-keep-two.sh
sudo install -m 644 -o root -g wheel "$SCRIPT_DIR/com.casper.tm-keep-two.plist" /Library/LaunchDaemons/com.casper.tm-keep-two.plist
sudo launchctl bootout system/com.casper.tm-keep-two 2>/dev/null || true
sudo launchctl bootstrap system /Library/LaunchDaemons/com.casper.tm-keep-two.plist
echo "tm-keep-two installed: keeps the newest backup plus the newest one at least a week old, checked daily at 04:30"

# The watchdog runs as the user (LaunchAgent) so it can SSH to the NAS
# with the user's key and alert through nas-tm-alert there.
sudo install -m 755 "$SCRIPT_DIR/tm-watchdog.sh" /usr/local/bin/tm-watchdog.sh
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
install -m 644 "$SCRIPT_DIR/com.casper.tm-watchdog.plist" "$HOME/Library/LaunchAgents/com.casper.tm-watchdog.plist"
launchctl bootout "gui/$(id -u)/com.casper.tm-watchdog" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.casper.tm-watchdog.plist"
echo "tm-watchdog installed: hourly checks for empty or stale backups and pruning failures, alerting through the NAS"
