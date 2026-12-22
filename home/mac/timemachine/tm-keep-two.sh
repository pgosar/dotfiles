#!/bin/bash
# Keep two Time Machine backups: the newest, and the newest one that
# is at least a week old. Every backup is a complete restorable copy,
# so these two are the current and the week-old recovery points.
# Runs daily as root; no-ops while a backup is running.
TM="${TMUTIL:-/usr/bin/tmutil}"
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

if "$TM" status 2>/dev/null | grep -q 'Running = 1'; then
  log "backup running, skipping"
  exit 0
fi

mount_point="$("$TM" machinedirectory 2>&1)" || {
  log "ERROR: machinedirectory failed: $mount_point"
  exit 1
}

# -t prints one timestamp per backup. Plain listbackups prints snapshot
# mount paths with the timestamp component doubled, which delete -p
# rejects, so never feed those paths back to tmutil.
timestamps="$("$TM" listbackups -t -d "$mount_point" 2>&1)"
status=$?
if [ "$status" -ne 0 ]; then
  case "$timestamps" in
    *"No backups found"*)
      log "no snapshot backups yet, nothing to prune"
      exit 0
      ;;
    *)
      log "ERROR: listbackups failed ($status): $timestamps"
      exit 1
      ;;
  esac
fi

candidates=()
while IFS= read -r ts; do
  case "$ts" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9])
      candidates+=("$ts")
      ;;
    "")
      ;;
    *)
      log "ERROR: unexpected listbackups line: $ts"
      exit 1
      ;;
  esac
done <<< "$timestamps"

total=${#candidates[@]}
if [ "$total" -le 2 ]; then
  log "$total backup(s), nothing to prune"
  exit 0
fi

week_ago=$(( $(date +%s) - 604800 ))
keep_newest="${candidates[$((total - 1))]}"
keep_week=""
for ((i = total - 2; i >= 0; i--)); do
  epoch="$(date -j -f '%Y-%m-%d-%H%M%S' "${candidates[$i]}" +%s 2>/dev/null)" || {
    log "ERROR: cannot parse timestamp ${candidates[$i]}"
    exit 1
  }
  if [ "$epoch" -le "$week_ago" ]; then
    keep_week="${candidates[$i]}"
    break
  fi
done

log "keeping newest $keep_newest and week-old ${keep_week:-none} of $total backups"
failures=0
for ts in "${candidates[@]}"; do
  if [ "$ts" != "$keep_newest" ] && [ "$ts" != "$keep_week" ]; then
    log "deleting: $ts"
    if ! "$TM" delete -d "$mount_point" -t "$ts"; then
      log "ERROR: delete failed for: $ts"
      failures=$((failures + 1))
    fi
  fi
done
[ "$failures" -eq 0 ] || exit 1
exit 0
