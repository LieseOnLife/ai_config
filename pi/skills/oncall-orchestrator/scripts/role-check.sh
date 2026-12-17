#!/usr/bin/env bash
# Refresh Primary from its schedule; /morning and the orchestrator refresh IH and ITAR.
set -uo pipefail
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
mkdir -p "$state/role-check" || exit 1
primary=$state/role-check/primary.$$.json
merged=$state/role-check/window.$$.json
trap 'rm -f "$primary" "$merged"' EXIT
# Bound the fixed read-only lookup, including children if OAuth waits for a browser.
bounded() {
  /usr/bin/perl -MPOSIX -e 'my $seconds = shift; my $pid = fork(); defined $pid or exit 1; if (!$pid) { POSIX::setsid(); exec @ARGV; exit 127 } $SIG{ALRM} = sub { kill "KILL", -$pid; waitpid($pid, 0); exit 124 }; alarm $seconds; waitpid($pid, 0); alarm 0; exit(($? & 127) ? 128 + ($? & 127) : $? >> 8)' "$@"
}
# Keys expand only inside the dd-auth child shell, never in the command transcript.
# shellcheck disable=SC2016
if ! bounded 25 dd-auth --domain app.datadoghq.com -- sh -c 'curl -sf --max-time 15 -H "DD-API-KEY: $DD_API_KEY" -H "DD-APPLICATION-KEY: $DD_APP_KEY" "https://api.datadoghq.com/api/v2/on-call/schedules/3b7118c5-b12e-4a9e-ade8-6ce97f759af6/on-call?include=user"' </dev/null | jq -e -c '
  def epoch: sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601;
  . as $response | .data.relationships.user.data.id as $id |
  ([ $response.included[]? | select(.id == $id and .type == "users") ][0]) as $user |
  select($id != null and ($user.attributes.email | type == "string")) |
  {confirmed:(($user.attributes.email | ascii_downcase) == "saje.liese@datadoghq.com"), start:($response.data.attributes.start | epoch), end:($response.data.attributes.end | epoch)} |
  select(.start < .end)' >"$primary"; then
  echo 'Oncall: Primary lookup failed; retaining prior window' >&2
  exit 1
fi
# Merge into the latest window so unrelated known roles survive.
base=$state/window.json
if [[ -s "$base" ]]; then
  jq --slurpfile p "$primary" '.roles = (.roles // {}) | .roles.primary = $p[0]' "$base" >"$merged" || exit 1
else
  jq -n --slurpfile p "$primary" '{space:"Oncall",roles:{primary:$p[0]}}' >"$merged" || exit 1
fi
mv "$merged" "$base"
