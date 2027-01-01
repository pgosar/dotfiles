#!/bin/bash
# Automated iMessage export for Katrina conversation
# Runs via LaunchAgent on MacBook, syncs to NAS
# Silently skips sync if NAS unreachable
#
# imsg mints new UUID asset filenames on every export, which made each
# rsync a full re-transfer. katrina-stabilize.py renames assets to
# content hashes (and stamps deterministic mtimes) after the export,
# so unchanged files are skipped and a nightly sync is incremental.
# If the export or the stabilizer check fails, nothing syncs: the NAS
# copy is never replaced by an unverified export.

set -euo pipefail

EXPORT_DIR="/Users/chilly/imsg-export/katrina"
CHAT_ID="ab:pk:125"
NAS_LAN="chilly@192.168.1.218"
NAS_TS="nas"
NAS_PATH="/data/personal/katrina/chat-history/"
LOG="/tmp/katrina-imsg-export.log"
STABILIZE="$(dirname "$0")/katrina-stabilize.py"

echo "[$(date)] Starting export" >> "$LOG"

# Export from iMessage database
/opt/homebrew/bin/imsg export -o "$EXPORT_DIR" "$CHAT_ID" >> "$LOG" 2>&1

# Stable content-hash names; refuses (nonzero) on a bad export
/usr/bin/python3 "$STABILIZE" "$EXPORT_DIR" >> "$LOG" 2>&1

# Sync to NAS, LAN first, Tailscale fallback (skip silently if unreachable)
NAS_HOST=""
if ssh -i ~/.ssh/id_ed25519_nas -o ConnectTimeout=5 -o BatchMode=yes "$NAS_LAN" true 2>/dev/null; then
    NAS_HOST="$NAS_LAN"
    echo "[$(date)] Syncing over LAN" >> "$LOG"
elif ssh -i ~/.ssh/id_ed25519_nas -o ConnectTimeout=10 -o BatchMode=yes "$NAS_TS" true 2>/dev/null; then
    NAS_HOST="$NAS_TS"
    echo "[$(date)] Syncing over Tailscale" >> "$LOG"
fi
if [ -n "$NAS_HOST" ]; then
    rsync -az --partial --delete-after --stats -e "ssh -i ~/.ssh/id_ed25519_nas -o ConnectTimeout=10 -o ServerAliveInterval=30" "$EXPORT_DIR/" "$NAS_HOST:$NAS_PATH" >> "$LOG" 2>&1
    echo "[$(date)] Sync complete" >> "$LOG"
else
    echo "[$(date)] NAS unreachable, skipping sync" >> "$LOG"
fi
