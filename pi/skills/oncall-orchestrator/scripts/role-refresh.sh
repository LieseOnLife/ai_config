#!/usr/bin/env bash
# Share the two-hour Primary lookup limit between the supervisor and sentinel.
set -uo pipefail
[[ $# == 1 ]] || { echo 'usage: role-refresh.sh ROLE_CHECK' >&2; exit 2; }
state=${AGENT_SUPERVISOR_STATE:-$HOME/.local/state/agent-supervisor}
mkdir -p "$state" || exit 1
if [[ ${ONCALL_PRIMARY_LOCKED:-0} != 1 ]]; then
  export ONCALL_PRIMARY_LOCKED=1
  exec perl -MFcntl=:flock -e '
    open my $fh, ">>", shift or die "Oncall Primary lock: $!\n";
    flock $fh, LOCK_EX or die "Oncall Primary lock: $!\n";
    system @ARGV;
    exit($? == -1 ? 1 : $? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$state/oncall-role-check.lock" "$BASH" "$0" "$1"
fi
now=$(date +%s)
last=0; [[ ! -f $state/oncall-role-check ]] || read -r last <"$state/oncall-role-check"
(( now - last >= 7200 )) || exit 0
printf '%s\n' "$now" >"$state/oncall-role-check" || exit 1
"$1"
