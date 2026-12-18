#!/usr/bin/env bash
# Source from the launchers and watcher. Only a stable, old bare shell is dead.
at_shell() {
  jq -e '.state == "live" and .pid != null and .foreground.pid == .pid and (.foreground.name | strings | test("^-?(zsh|bash|fish|sh|dash|ksh)$"))' <<<"$1" >/dev/null
}
terminal_state() {
  local target=$1 info=$2 now created pid second
  if ! jq -e '.state == "live"' <<<"$info" >/dev/null; then echo ended; return; fi
  if ! at_shell "$info"; then echo occupied; return; fi
  now=$(date +%s) || { echo unknown; return; }
  created=$(jq -r '.created_ms // empty' <<<"$info")
  # Missing creation metadata cannot establish that startup has finished.
  if [[ ! $created =~ ^[0-9]+$ ]] || (( now * 1000 - created < 90000 )); then echo occupied; return; fi
  pid=$(jq -r '.pid' <<<"$info")
  sleep 3 || { echo unknown; return; }
  second=$(hc get "$target" --json </dev/null 2>/dev/null) || { echo unknown; return; }
  if ! jq -e '.state == "live"' <<<"$second" >/dev/null; then echo ended; return; fi
  if at_shell "$second" && jq -e --argjson pid "$pid" --argjson created "$created" '.pid == $pid and .created_ms == $created' <<<"$second" >/dev/null; then
    echo shell
  else
    echo occupied
  fi
}
