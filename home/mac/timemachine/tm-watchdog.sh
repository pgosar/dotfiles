#!/bin/bash
# Watch Time Machine from the MacBook side and alert through the NAS.
#
# The NAS watchdog sees bundle size and write times. Only the Mac can
# see whether backups list correctly and whether pruning works, which
# is exactly what failed silently in Dec 2026. Runs hourly as a
# LaunchAgent. Checks, when the destination is reachable from home:
#   - a destination is configured
#   - listbackups returns at least one backup
#   - the newest backup is under 48 hours old
#   - pruning has succeeded in the last 96 hours (it runs daily, but
#     the destination is often unmounted at run time, so one failed
#     run is normal; four days without a success is not)
#   - no delete failure in the last 25 hours
# When the destination is unreachable the Mac is away from home, so
# stale and pruning checks are skipped and the NAS is told "away" so
# its stale check stays quiet too. Alerts go to nas-tm-alert on the
# NAS over SSH, which pushes to the iPhone and posts to Discord, once
# per condition. If SSH fails, a local macOS notification is the
# fallback so the failure is still visible on this machine.
TM="${TMUTIL:-/usr/bin/tmutil}"
KEEP_TWO_LOG="${TM_KEEP_TWO_LOG:-/var/log/tm-keep-two.log}"
STALE_SECONDS="${TM_WATCHDOG_STALE_SECONDS:-172800}"
PRUNE_OK_SECONDS="${TM_WATCHDOG_PRUNE_OK_SECONDS:-345600}"
NOW="${TM_WATCHDOG_NOW_EPOCH:-$(date +%s)}"
# Overridable for tests: a command that takes the same arguments as
# nas-tm-alert. By default, run it on the NAS over SSH.
ALERT_CMD="${TM_WATCHDOG_ALERT_CMD:-}"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

send_alert() {
  # send_alert KEY MESSAGE   or   send_alert --clear KEY MESSAGE
  # send_alert --heartbeat STATE
  if [ -n "$ALERT_CMD" ]; then
    # shellcheck disable=SC2086
    $ALERT_CMD "$@"
    return $?
  fi
  # Quote each argument for the remote shell.
  remote=""
  for arg in "$@"; do
    escaped="$(printf '%s' "$arg" | sed "s/'/'\\\\''/g")"
    remote="$remote '$escaped'"
  done
  ssh -o BatchMode=yes -o ConnectTimeout=10 nas \
    "sudo -n /usr/local/sbin/nas-tm-alert$remote"
}

alert() {
  if ! send_alert "$1" "$2"; then
    log "ERROR: could not send alert $1 through the NAS"
    /usr/bin/osascript -e "display notification \"$2\" with title \"Time Machine watchdog\"" 2>/dev/null || true
    return 1
  fi
}
clear_alert() { send_alert --clear "$1" "$2" >/dev/null 2>&1 || true; }

destination_info="$("$TM" destinationinfo 2>&1)"
if ! printf '%s' "$destination_info" | grep -q 'URL'; then
  log "ERROR: no Time Machine destination configured"
  alert no-destination "Time Machine: no backup destination is configured on the MacBook."
  exit 1
fi
clear_alert no-destination "Time Machine: a backup destination is configured again."

dest_host="$(printf '%s' "$destination_info" | sed -n 's/.*URL[[:space:]]*:[[:space:]]*[a-z]*:\/\/\([^@\/]*@\)\{0,1\}\([^\/:]*\).*/\2/p' | head -n 1)"
reachable=1
if [ -n "$dest_host" ] && [ -z "${TM_WATCHDOG_SKIP_PROBE:-}" ]; then
  if ! /usr/bin/nc -z -w 3 "$dest_host" 445 >/dev/null 2>&1; then
    reachable=0
  fi
fi

if [ "$reachable" -eq 0 ]; then
  log "destination $dest_host unreachable, assuming away from home; skipping checks"
  send_alert --heartbeat away >/dev/null 2>&1 || true
  exit 0
fi
send_alert --heartbeat home >/dev/null 2>&1 || true

bad=0

timestamps="$("$TM" listbackups -t 2>&1)"
list_status=$?
newest=""
count=0
if [ "$list_status" -eq 0 ]; then
  while IFS= read -r ts; do
    case "$ts" in
      [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9])
        count=$((count + 1))
        newest="$ts"
        ;;
    esac
  done <<EOF
$timestamps
EOF
fi

if [ "$list_status" -ne 0 ] || [ "$count" -eq 0 ]; then
  bad=1
  log "ERROR: listbackups status=$list_status count=$count: $timestamps"
  alert empty-listbackups "Time Machine: destination exists but listbackups returns no backups (status $list_status). Backup history may be unreadable."
else
  clear_alert empty-listbackups "Time Machine: listbackups works again ($count backups)."
  newest_epoch="$(date -j -f '%Y-%m-%d-%H%M%S' "$newest" +%s 2>/dev/null || echo 0)"
  age_seconds=$((NOW - newest_epoch))
  if [ "$age_seconds" -gt "$STALE_SECONDS" ]; then
    bad=1
    log "ERROR: newest backup $newest is $((age_seconds / 3600))h old"
    alert stale-backup "Time Machine: newest backup is $newest, $((age_seconds / 3600)) hours old, while at home. Backups are not completing."
  else
    clear_alert stale-backup "Time Machine: newest backup is fresh again ($newest)."
    log "newest backup $newest, $count total, age $((age_seconds / 3600))h"
  fi
fi

# Pruning health from the keep-two log. A success line is a prune, a
# nothing-to-prune, or a no-snapshots-yet outcome.
last_success_epoch=0
last_delete_error_epoch=0
if [ -r "$KEEP_TWO_LOG" ]; then
  while IFS= read -r line; do
    stamp="$(printf '%s' "$line" | cut -c1-19)"
    epoch="$(date -j -f '%Y-%m-%d %H:%M:%S' "$stamp" +%s 2>/dev/null || echo 0)"
    [ "$epoch" -gt 0 ] || continue
    case "$line" in
      *"keeping newest"*|*"nothing to prune"*|*"no snapshot backups yet"*)
        [ "$epoch" -gt "$last_success_epoch" ] && last_success_epoch="$epoch"
        ;;
      *"ERROR: delete failed"*)
        [ "$epoch" -gt "$last_delete_error_epoch" ] && last_delete_error_epoch="$epoch"
        ;;
    esac
  done < "$KEEP_TWO_LOG"
fi

if [ "$last_delete_error_epoch" -gt 0 ] && [ $((NOW - last_delete_error_epoch)) -lt 90000 ]; then
  bad=1
  log "ERROR: keep-two delete failed within the last 25h"
  alert prune-failed "Time Machine: pruning failed to delete a backup in the last day. See /var/log/tm-keep-two.log on the MacBook."
elif [ "$last_success_epoch" -eq 0 ] || [ $((NOW - last_success_epoch)) -gt "$PRUNE_OK_SECONDS" ]; then
  bad=1
  if [ "$last_success_epoch" -eq 0 ]; then
    detail="no successful prune found in $KEEP_TWO_LOG"
  else
    detail="last successful prune was $(( (NOW - last_success_epoch) / 3600 )) hours ago"
  fi
  log "ERROR: pruning unhealthy: $detail"
  alert prune-failed "Time Machine: pruning is not succeeding ($detail). Snapshots will pile up toward the cap. See /var/log/tm-keep-two.log."
else
  clear_alert prune-failed "Time Machine: pruning succeeded again within the last $((PRUNE_OK_SECONDS / 3600)) hours."
  log "pruning last succeeded $(( (NOW - last_success_epoch) / 3600 ))h ago"
fi

[ "$bad" -eq 0 ] && log "healthy"
exit "$bad"
