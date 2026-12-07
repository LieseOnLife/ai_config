#!/usr/bin/env bash
# Wait until a running slice needs the lead, then print what happened and exit 0.
# Usage: watch.sh <watch file> [seconds between passes, default 60]
#
# Watch file: one running slice per line, fields separated by spaces:
#   <target> <status file> <lines already handled> [<condition already handled>]
#   t7 /Users/saje.liese/.local/state/split/pool-pr1.status.md 1
#   ws2/t12 /home/bits/.local/state/split/pool-pr2.status.md 2 blocked
# A target with a machine prefix (ws2/t12) has its status file on that machine; give absolute paths.
#
# Events, one line each, then exit 0:
#   new <target> lines=<n>: <new status lines, joined with " | ">
#   gone <target>              hc says the terminal isn't live any more
#   unreachable <target>       hc couldn't look at it for 3 passes in a row (a dropped link, a
#                              removed terminal): find out which before handing the slice off again
#   blocked <target>: <glance> Herdr says it waits on someone (an ask dialog, or a 🅿️ glance)
# After handling an event, set that slice's handled lines to <n>, or its condition to
# gone/unreachable/blocked, and start the watcher again. Reset the condition to "-" once the
# slice moves on or you send it back to work.
set -uo pipefail

file=${1:-}
interval=${2:-60}
[[ -r "$file" ]] || { echo "usage: watch.sh <watch file> [seconds]" >&2; exit 2; }
[[ "$interval" =~ ^[0-9]+$ ]] || { echo "seconds must be a whole number" >&2; exit 2; }
# Consecutive failed looks per target, one file each (bash 3.2 has no associative arrays).
fails=$(mktemp -d) || exit 2
trap 'rm -rf "$fails"' EXIT

status_lines() {  # <target> <status file> → its lines, or nothing when it doesn't exist yet
  if [[ "$1" == */* ]]; then
    # hc exec stops at --timeout (60 s default, 600 s at most), so each read is short.
    hc exec --on "${1%%/*}" --timeout 30 sh -c 'cat "$1" 2>/dev/null; exit 0' _ "$2" </dev/null 2>/dev/null
  else
    cat "$2" 2>/dev/null
  fi
}

while :; do
  while read -r target status handled seen _rest; do
    [[ -z "${target:-}" || "$target" == \#* ]] && continue
    [[ "$handled" =~ ^[0-9]+$ ]] || { echo "bad handled-lines count for $target: $handled" >&2; exit 2; }
    content=$(status_lines "$target" "$status")
    count=$(printf '%s' "$content" | grep -c '' || true)
    if (( count > handled )); then
      echo "new $target lines=$count: $(printf '%s\n' "$content" | tail -n +"$((handled + 1))" | paste -sd '|' - | sed 's/|/ | /g')"
      exit 0
    fi
    key=${target//\//_}
    if ! info=$(hc get "$target" --json 2>/dev/null </dev/null) || [[ -z "$info" ]]; then
      n=$(( $(cat "$fails/$key" 2>/dev/null || echo 0) + 1 ))
      echo "$n" >"$fails/$key"
      (( n >= 3 )) && [[ "${seen:-}" != unreachable ]] && { echo "unreachable $target"; exit 0; }
      continue
    fi
    rm -f "$fails/$key"
    state=$(jq -r '.state // empty' <<<"$info" 2>/dev/null)
    if [[ "$state" != live ]]; then
      [[ "${seen:-}" == gone ]] || { echo "gone $target"; exit 0; }
      continue
    fi
    glance=$(jq -r '.labels["workstreams.glance"] // ""' <<<"$info")
    if [[ "$(jq -r 'if (.status | type) == "object" then .status.state else (.status // "") end' <<<"$info")" == blocked || "$glance" == 🅿* ]]; then
      [[ "${seen:-}" == blocked ]] || { echo "blocked $target: ${glance:0:120}"; exit 0; }
    fi
  done <"$file"
  sleep "$interval"
done
