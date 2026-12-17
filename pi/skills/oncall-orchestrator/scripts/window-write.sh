#!/usr/bin/env bash
# Merge role updates from stdin into window.json under the shared kernel lock.
set -uo pipefail
umask 077
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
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
  base=$1 input=$2 output=$3
  if [[ -s "$base" ]]; then
    jq -s '\''.[0] as $base | .[1] as $update | ($base + $update) | .roles = (($base.roles // {}) + $update.roles)'\'' "$base" "$input" >"$output" || exit 1
  else
    jq '\''.space = (.space // "Oncall")'\'' "$input" >"$output" || exit 1
  fi
  mv "$output" "$base"
' _ "$state/window.json" "$input" "$output"
