#!/usr/bin/env bash
# Desktop notification for something Saje must act on, sent at most once per key.
# Usage: notify.sh --state-dir DIR --key KEY TITLE MESSAGE
# Keys are recorded in DIR/notified.txt; a repeated key is a silent no-op.
set -uo pipefail
state='' key=''
while (($#)); do
  case "$1" in
    --state-dir) state=${2:?}; shift 2;;
    --key) key=${2:?}; shift 2;;
    *) break;;
  esac
done
(( $# == 2 )) && [[ -n "$state" && -n "$key" ]] || { echo 'usage: notify.sh --state-dir DIR --key KEY TITLE MESSAGE' >&2; exit 2; }
title=$1 message=$2
log=$state/notified.txt
touch "$log" || exit 1
grep -Fxq -- "$key" "$log" && exit 0
if command -v terminal-notifier >/dev/null; then
  terminal-notifier -title "$title" -message "$message" -sound default -group "oncall:$key" >/dev/null || exit 1
else
  # Values travel as argv, never interpolated into the AppleScript source.
  osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name "Glass"' -e 'end run' "$title" "$message" >/dev/null || exit 1
fi
printf '%s\n' "$key" >>"$log"
