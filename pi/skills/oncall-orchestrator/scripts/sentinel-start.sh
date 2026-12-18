#!/usr/bin/env bash
# Start one laptop role sentinel, with the check and launch under a kernel lock.
set -uo pipefail
# shellcheck source=terminal-state.sh
# shellcheck source-path=SCRIPTDIR source=terminal-state.sh
source "$(dirname "$0")/terminal-state.sh"
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
launcher=${ONCALL_OPEN_TAB:-$HOME/.pi/agent/skills/split-agent/scripts/open-tab.sh}
brief=${ONCALL_SENTINEL_BRIEF:-$HOME/.pi/agent/skills/oncall-orchestrator/sentinel-brief.md}
dry=0
case ${1:-} in '') ;; --dry-run) dry=1;; *) echo 'usage: sentinel-start.sh [--dry-run]' >&2; exit 2;; esac
mkdir -p "$state" || exit 1
if [[ ${ONCALL_SENTINEL_LOCKED:-0} != 1 && $dry == 0 ]]; then
  export ONCALL_SENTINEL_LOCKED=1
  exec perl -MFcntl=:flock -e '
    open my $fh, ">>", shift or die "sentinel lock: $!\n";
    flock $fh, LOCK_EX or die "sentinel lock: $!\n";
    system @ARGV;
    exit($? == -1 ? 1 : $? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$state/sentinel.lock" "$BASH" "$0"
fi
listing=$(hc ls --json --label workstreams.role=sentinel </dev/null) || exit 1
addresses=$(jq -er '[.terminals[] | select(.state == "live" and (.address | contains("/") | not)) | .address] | .[]' <<<"$listing") || {
  # jq -e returns one for an empty stream, which is the usual first start.
  jq -e '.terminals | type == "array"' <<<"$listing" >/dev/null || exit 1
  addresses=''
}
while IFS= read -r address; do
  [[ -n $address ]] || continue
  info=$(hc get "$address" --json </dev/null) || exit 1
  terminal_status=$(terminal_state "$address" "$info") || exit 1
  case $terminal_status in
    unknown) echo 'Oncall: cannot check sentinel terminal' >&2; exit 1;;
    shell) if (( ! dry )); then hc kill "$address" </dev/null >/dev/null || exit 1; fi; continue;;
    ended) continue;;
    occupied)
      now=$(date +%s)
      created=$(jq -r '.created_ms // empty' <<<"$info")
      beat=0
      if [[ $created =~ ^[0-9]+$ ]]; then beat=$((created / 1000)); fi
      if [[ -f $state/role-watch.heartbeat ]]; then
        mtime=$(stat -f '%m' "$state/role-watch.heartbeat" 2>/dev/null) || mtime=''
        if [[ ! $mtime =~ ^[0-9]+$ ]]; then mtime=$(stat -c '%Y' "$state/role-watch.heartbeat" 2>/dev/null) || exit 1; fi
        (( mtime > beat )) && beat=$mtime
      fi
      nudge=$state/sentinel-nudge-${address//\//_}
      last=0; [[ ! -f $nudge ]] || read -r last <"$nudge"
      if (( beat > 0 && now - beat > 3600 && now - last >= 3600 )); then
        if (( dry )); then echo "would nudge stale Oncall role sentinel: $address"
        else
          hc send -- "$address" 'Supervisor: the Oncall role watcher heartbeat is stale. Restart the role-watch job.' </dev/null >/dev/null || exit 1
          printf '%s\n' "$now" >"$nudge" || exit 1
          echo "nudged stale Oncall role sentinel: $address"
        fi
      else echo "Oncall roles already live: $address"; fi
      exit 0;;
  esac
done <<<"$addresses"
if (( dry )); then echo 'would start Oncall role sentinel'; exit 0; fi
[[ -r $brief ]] || { echo 'Oncall: sentinel brief is not readable' >&2; exit 1; }
result=$("$launcher" --host herdr --agent omp --model ai-gw-logical/glm-5-3-flash:low --brief "$brief" --name '🎻 Oncall roles' --folder "$HOME" --new-space '🌧️ Oncall') || exit 1
target=${result##*target=}; target=${target%% *}
[[ -n $target && $target != "$result" ]] || { echo "Oncall: sentinel launcher returned no target: $result" >&2; exit 1; }
hc label "$target" workstreams.role=sentinel workstreams.project=Oncall </dev/null >/dev/null || exit 1
echo "Oncall roles started: $target"
