#!/usr/bin/env bash
# Merge role updates from stdin into window.json under the shared short-lived lock.
set -uo pipefail
umask 077
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
mkdir -p "$state" || exit 1
input=$(mktemp "$state/.window-input.XXXXXX") || exit 1
output=$(mktemp "$state/.window-output.XXXXXX") || { rm -f "$input"; exit 1; }
lock=$state/.window.lock
held=0
cleanup() {
  rm -f "$input" "$output"
  if (( held )); then rmdir "$lock" 2>/dev/null || true; fi
}
trap cleanup EXIT
cat >"$input" || exit 1
jq -e 'type == "object" and (.roles | type == "object")' "$input" >/dev/null || { echo 'Oncall: expected a role update object' >&2; exit 1; }
# A crashed writer's empty lock is stale after two minutes. Bound contention.
for ((attempt=0; attempt<200; attempt++)); do
  if mkdir "$lock" 2>/dev/null; then held=1; break; fi
  modified=$(stat -f '%m' "$lock" 2>/dev/null) || modified=$(stat -c '%Y' "$lock" 2>/dev/null || true)
  if [[ $modified =~ ^[0-9]+$ ]] && (( $(date +%s) - modified >= 120 )); then
    rmdir "$lock" 2>/dev/null || true
  fi
  sleep 0.1
done
if (( ! held )); then echo 'Oncall: window lock busy' >&2; exit 1; fi
base=$state/window.json
if [[ -s "$base" ]]; then
  jq -s '.[0] as $base | .[1] as $update | ($base + $update) | .roles = (($base.roles // {}) + $update.roles)' "$base" "$input" >"$output" || exit 1
else
  jq '.space = (.space // "Oncall")' "$input" >"$output" || exit 1
fi
mv "$output" "$base"
