#!/usr/bin/env bash
# Start at most one Oncall orchestrator during a confirmed role window.
# ONCALL_STATE_DIR and ONCALL_OPEN_TAB allow isolated supervisor tests.
set -uo pipefail
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
launcher=${ONCALL_OPEN_TAB:-$HOME/.pi/agent/skills/split-agent/scripts/open-tab.sh}
dry=0
case "${1:-}" in '') ;; --dry-run) dry=1;; *) echo 'usage: start.sh [--dry-run]' >&2; exit 2;; esac
[[ -f "$state/window.json" ]] || exit 0
now=$(date +%s)
if ! jq -e --argjson now "$now" '.roles | type == "object" and any(.[]; .confirmed == true and (.start | type == "number") and (.end | type == "number") and .start <= $now and $now < .end)' "$state/window.json" >/dev/null; then
  exit 0
fi
if ! listing=$(hc ls --json --label workstreams.kind=oncall </dev/null); then
  echo 'Oncall: cannot check Herdr; start skipped' >&2; exit 1
fi
existing=$(jq -r '[.terminals[] | select(.state == "live") | .address] | .[0] // empty' <<<"$listing")
if [[ -n "$existing" ]]; then echo "Oncall already live: $existing"; exit 0; fi
if (( dry )); then echo 'would start Oncall orchestrator'; exit 0; fi
mkdir -p "$state" "$HOME/.local/state/split" || exit 1
lock=$state/.start.lock
if ! mkdir "$lock" 2>/dev/null; then echo "Oncall start already guarded: $lock"; exit 0; fi
trap 'rmdir "$lock" 2>/dev/null || true' EXIT
# Recheck under the common morning/supervisor lock.
if ! listing=$(hc ls --json --label workstreams.kind=oncall </dev/null); then
  echo 'Oncall: cannot recheck Herdr; start skipped' >&2; exit 1
fi
existing=$(jq -r '[.terminals[] | select(.state == "live") | .address] | .[0] // empty' <<<"$listing")
if [[ -n "$existing" ]]; then echo "Oncall already live: $existing"; exit 0; fi
space=$(jq -r '.space // "Oncall"' "$state/window.json")
brief=$HOME/.local/state/split/oncall-orchestrator.md
cat >"$brief" <<EOF
# Oncall orchestrator
Read ~/.pi/agent/skills/oncall-orchestrator/SKILL.md and follow it. The role window is at $state/window.json. Set your labels before any other action.
EOF
result=$("$launcher" --host herdr --agent omp --brief "$brief" --name '🎻 Oncall' --folder "$HOME" --new-space "$space" --config "$HOME/.omp/agent/orchestrator.yml") || exit 1
target=${result##*target=}; target=${target%% *}
[[ -n "$target" && "$target" != "$result" ]] || { echo "Oncall: launcher returned no target: $result" >&2; trap - EXIT; exit 1; }
# Keep the guard until the new agent has marked itself; otherwise a concurrent pass can duplicate it.
for _ in {1..30}; do
  info=$(hc get "$target" --json </dev/null 2>/dev/null) || info='{}'
  if jq -e '.state == "live" and .labels["workstreams.role"] == "orchestrator" and .labels["workstreams.kind"] == "oncall"' <<<"$info" >/dev/null; then
    echo "Oncall started: $target"; exit 0
  fi
  sleep 1
done
# A running but not-yet-labelled tab is ambiguous; leave the guard for inspection.
trap - EXIT
echo "Oncall: $target did not mark itself; inspect $lock before retrying" >&2
exit 1
