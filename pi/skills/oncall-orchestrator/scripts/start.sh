#!/usr/bin/env bash
# Start at most one Oncall orchestrator during a confirmed role window.
# --active starts nothing: it prints the week folder that needs a running watcher and exits 0, or exits 1.
# That is this week's while a confirmed role is open, or the last watched week's until its handoff is wrapped.
# ONCALL_STATE_DIR and ONCALL_OPEN_TAB allow isolated supervisor tests.
set -uo pipefail
# shellcheck source=terminal-state.sh
# shellcheck source-path=SCRIPTDIR source=terminal-state.sh
source "$(dirname "$0")/terminal-state.sh"
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
launcher=${ONCALL_OPEN_TAB:-$HOME/.pi/agent/skills/split-agent/scripts/open-tab.sh}
dry=0 query=0
case "${1:-}" in '') ;; --dry-run) dry=1;; --active) query=1;; *) echo 'usage: start.sh [--dry-run | --active]' >&2; exit 2;; esac
[[ -f "$state/window.json" ]] || exit "$query"
now=$(date +%s)
days=$(( $(date +%u) - 1 ))
week=$(date -v-"${days}"d +%F 2>/dev/null || date -d "$days days ago" +%F)
wrap_marker() {
  if [[ ! -s "$1/wrapped" ]]; then echo '{}'; return; fi
  jq -ce 'select((.at | type) == "number" and (.roles | type) == "array")' "$1/wrapped" || { echo 'Oncall: invalid wrap marker' >&2; return 1; }
}
wrapped=$(wrap_marker "$state/$week") || exit 1
if ! jq -e --argjson now "$now" --argjson wrapped "$wrapped" '.roles | type == "object" and any(to_entries[]; . as $role | .value.confirmed == true and (.value.start | type == "number") and (.value.end | type == "number") and .value.start <= $now and $now < .value.end and (($wrapped.roles // [] | index($role.key)) == null or .value.start > $wrapped.at))' "$state/window.json" >/dev/null; then
  (( query )) || exit 0
  # The watcher records each role it saw confirmed. One missing from the wrap marker still needs its handoff,
  # even if its scheduled start predates the marker: the role may have been confirmed after that wrap.
  watched=''
  for seen in "$state"/20??-??-??/confirmed-roles.json; do [[ ! -f "$seen" ]] || watched=$seen; done
  [[ -n "$watched" ]] || exit 1
  wrapped=$(wrap_marker "${watched%/*}") || exit 1
  jq -e --argjson wrapped "$wrapped" 'any(to_entries[]; . as $role | ($wrapped.roles // [] | index($role.key)) == null or .value.start > $wrapped.at)' "$watched" >/dev/null || exit 1
  echo "${watched%/*}"; exit 0
fi
if (( query )); then echo "$state/$week"; exit 0; fi
mkdir -p "$state" "$HOME/.local/state/split" || exit 1
# Serialize discovery, cleanup and launch; the kernel releases the lock on a crash.
if [[ ${ONCALL_START_LOCKED:-0} != 1 && $dry == 0 ]]; then
  export ONCALL_START_LOCKED=1
  exec perl -MFcntl=:flock -e '
    open my $fh, ">>", shift or die "Oncall start lock: $!\n";
    flock $fh, LOCK_EX or die "Oncall start lock: $!\n";
    system @ARGV;
    exit($? == -1 ? 1 : $? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$state/start.lock" "$BASH" "$0"
fi
find_existing() {
  local listing oncall existing info address terminal_status
  listing=$(hc ls --json --label workstreams.kind=oncall </dev/null) || return 1
  oncall=$(jq -ec '[.terminals[] | select(.state == "live") | .address]' <<<"$listing") || return 1
  listing=$(hc ls --json --label workstreams.role=orchestrator --label workstreams.project=Oncall </dev/null) || return 1
  existing=$(jq -er --argjson oncall "$oncall" '[.terminals[] | select(.state == "live" and (.address as $address | $oncall | index($address) == null)) | .address] | .[0] // ""' <<<"$listing") || return 1
  if [[ -n "$existing" ]]; then printf 'project:%s\n' "$existing"; return; fi
  while IFS= read -r address; do
    [[ -n "$address" ]] || continue
    info=$(hc get "$address" --json </dev/null) || return 1
    terminal_status=$(terminal_state "$address" "$info") || return 1
    case "$terminal_status" in
      occupied) printf 'oncall:%s\n' "$address"; return;;
      unknown) return 1;;
      shell) if (( ! dry )); then hc kill "$address" </dev/null >/dev/null || return 1; fi;;
      ended) ;;
    esac
  done < <(jq -r '.[]' <<<"$oncall")
}
if ! existing=$(find_existing); then
  echo 'Oncall: cannot recheck Herdr; start skipped' >&2; exit 1
fi
if [[ "$existing" == project:* ]]; then echo "Oncall project slot held by non-Oncall orchestrator ${existing#project:}" >&2; exit 1; fi
if [[ -n "$existing" ]]; then echo "Oncall already live: ${existing#oncall:}"; exit 0; fi
[[ -r "$HOME/.omp/agent/orchestrator.yml" ]] || { echo 'Oncall: orchestrator config is not readable' >&2; exit 1; }
if (( dry )); then echo 'would start Oncall orchestrator'; exit 0; fi
space=$(jq -r '.space // "📟 Oncall: 🎻Orchestrator"' "$state/window.json")
brief=$HOME/.local/state/split/oncall-orchestrator.md
cat >"$brief" <<EOF
# Oncall orchestrator
Read ~/.pi/agent/skills/oncall-orchestrator/SKILL.md and follow it. The role window is at $state/window.json. Set your labels before any other action.
EOF
result=$("$launcher" --host herdr --agent omp --brief "$brief" --name '🎻 Oncall' --folder "$HOME" --new-space "$space" --config "$HOME/.omp/agent/orchestrator.yml") || exit 1
target=${result##*target=}; target=${target%% *}
[[ -n "$target" && "$target" != "$result" ]] || { echo "Oncall: launcher returned no target: $result" >&2; exit 1; }
# Label it here, before the guard drops, so a concurrent pass sees it at once; the agent re-labels on resume.
hc label "$target" workstreams.role=orchestrator workstreams.kind=oncall workstreams.project=Oncall </dev/null >/dev/null \
  || { echo "Oncall: started $target but couldn't label it" >&2; exit 1; }
echo "Oncall started: $target"
