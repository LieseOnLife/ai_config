#!/usr/bin/env bash
# Merge role updates from stdin into window.json under the shared kernel lock.
set -uo pipefail
umask 077
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
mode=merge week='' now=0 week_start=0 end=0
if [[ ${1:-} == --topic && $# == 5 ]]; then
  mode=topic; week=$2; now=$3; week_start=$4; end=$5
elif (( $# )); then
  echo 'usage: window-write.sh [--topic WEEK NOW WEEK_START END]' >&2; exit 2
fi
mkdir -p "$state" || exit 1
input=$(mktemp "$state/.window-input.XXXXXX") || exit 1
output=$(mktemp "$state/.window-output.XXXXXX") || { rm -f "$input"; exit 1; }
trap 'rm -f "$input" "$output"' EXIT
cat >"$input" || exit 1
jq -e 'type == "object" and (.roles | type == "object")' "$input" >/dev/null || { echo 'Oncall: expected a role update object' >&2; exit 1; }
# Perl holds the lock while the child performs the entire read-merge-write.
# shellcheck disable=SC2016 # Variables inside the Perl and child shell expand there.
perl -MFcntl=:flock -e '
  my $lock = shift;
  open my $fh, ">>", $lock or die "Oncall window lock: $!\n";
  flock $fh, LOCK_EX or die "Oncall window lock: $!\n";
  system @ARGV;
  exit($? == -1 ? 1 : $? & 127 ? 128 + ($? & 127) : $? >> 8);
' "$state/window.lock" "$BASH" -c '
  base=$1 input=$2 output=$3 mode=$4 week=$5 now=$6 week_start=$7 end=$8
  if [[ $mode == topic ]]; then
    wrapped="$(dirname "$base")/$week/wrapped"
    marker='\''{}'\''
    if [[ -s $wrapped ]]; then
      marker=$(jq -ce '\''select((.at | type) == "number" and (.roles | type) == "array")'\'' "$wrapped") || exit 1
    fi
    if [[ -s $base ]]; then old=$(cat "$base") || exit 1; else old='\''{"space":"📟 Oncall: 🎻Orchestrator","roles":{}}'\''; fi
    jq -n --argjson old "$old" --slurpfile input "$input" --argjson marker "$marker" --argjson now "$now" --argjson week_start "$week_start" --argjson end "$end" '\''
      $old | .roles = ((.roles // {}) + (reduce ($input[0].roles | to_entries[]) as $role ({};
        ($old.roles[$role.key] // {}) as $prior |
        .[$role.key] = {confirmed:$role.value.confirmed, end:$end,
          start:(if ($prior.start | type) == "number" and $prior.start >= $week_start and $prior.start <= $now and
                    (($marker.roles // [] | index($role.key)) == null or $prior.start > $marker.at)
                 then $prior.start elif $role.value.confirmed then $now else 0 end)})))'\'' >"$output" || exit 1
  elif [[ -s "$base" ]]; then
    jq -s '\''.[0] as $base | .[1] as $update | ($base + $update) | .roles = (($base.roles // {}) + $update.roles)'\'' "$base" "$input" >"$output" || exit 1
  else
    jq '\''.space = (.space // "📟 Oncall: 🎻Orchestrator")'\'' "$input" >"$output" || exit 1
  fi
  mv "$output" "$base"
' _ "$state/window.json" "$input" "$output" "$mode" "$week" "$now" "$week_start" "$end"
