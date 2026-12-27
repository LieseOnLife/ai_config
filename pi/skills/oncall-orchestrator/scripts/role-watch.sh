#!/usr/bin/env bash
# Source in an omp bash job: Slack MCP commands are builtins in that session.
# ONCALL_ROLE_FIXTURE supplies a saved search response for isolated tests.
set -uo pipefail
case ${1:-} in '') once=0;; --once) once=1;; *) echo 'usage: role-watch.sh [--once]' >&2; exit 2;; esac
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
supervisor=${AGENT_SUPERVISOR_STATE:-$HOME/.local/state/agent-supervisor}
check=${ONCALL_ROLE_CHECK:-$here/role-check.sh}
start=${ONCALL_START:-$here/start.sh}
mkdir -p "$state" "$supervisor" || exit 1
role_log() { printf '%s %s\n' "$(date '+%F %T')" "$1" >>"$state/role-watch.log"; }
# The Slack MCP commands exist only in an omp session's own bash, not in a named background service.
if [[ -z ${ONCALL_ROLE_FIXTURE:-} ]] && ! type mcp-slack >/dev/null 2>&1; then
  role_log 'Slack MCP commands unavailable here: start role-watch as a plain bash job (timeout 0), not a named service'
  echo 'role-watch: Slack MCP commands unavailable; start it as a plain bash job with timeout 0, not a named service' >&2
  exit 3
fi
update_topic() {
  local response topic ih itar have_ih have_itar now days week week_start remaining end
  if [[ -n ${ONCALL_ROLE_FIXTURE:-} ]]; then
    response=$(cat "$ONCALL_ROLE_FIXTURE" 2>/dev/null) || return 1
  else
    response=$(mcp-slack search_channels --keywords cloud-accounts-support --natural-language-query '' --limit 20 2>/dev/null) || return 1
  fi
  # Extract only the fixed channel's Topic line; never log, execute or forward it.
  topic=$(jq -er '.results | split("### Result ") | map(select(test("(?m)^Name: #cloud-accounts-support$") and test("(?m)^Permalink: \\[link\\]\\(https://[^/]+/archives/C08MPTABY23\\)$"))) | if length == 1 then .[0] | split("\n") | map(select(startswith("Topic: "))) | if length == 1 then .[0] else error("missing or ambiguous topic") end else error("missing or ambiguous channel") end' <<<"$response" 2>/dev/null) || return 1
  ih=false; itar=false; have_ih=false; have_itar=false
  # A role field that names someone else means Saje doesn't hold it; a topic with no such field
  # leaves the recorded role alone. So does `IH: None`: the topic bot sets it every night outside
  # office hours (about 19:06 to 09:06), and the IH week continues. `ITAR: None` does clear ITAR.
  if grep -Eq '(^|[[:space:]])IH:[[:space:]]*[^[:space:]]' <<<"$topic" &&
    ! grep -Eq '(^|[[:space:]])IH:[[:space:]]*None([[:space:]]|$)' <<<"$topic"; then have_ih=true; fi
  if grep -Eq '(^|[[:space:]])ITAR:[[:space:]]*[^[:space:]]' <<<"$topic"; then have_itar=true; fi
  if grep -Eq '(^|[[:space:]])IH:[[:space:]]*<@U01D2L9K04T(\|[^>]*)?>([[:space:]]|$)' <<<"$topic"; then ih=true; fi
  if grep -Eq '(^|[[:space:]])ITAR:[[:space:]]*<@U01D2L9K04T(\|[^>]*)?>([[:space:]]|$)' <<<"$topic"; then itar=true; fi
  [[ $have_ih == true || $have_itar == true ]] || return 0
  now=$(date +%s) || return 1
  days=$(( $(date +%u) - 1 ))
  week=$(date -v-"${days}"d +%F 2>/dev/null || date -d "$days days ago" +%F) || return 1
  week_start=$(date -j -f '%Y-%m-%d %H:%M:%S' "$week 00:00:00" +%s 2>/dev/null || date -d "$week 00:00:00" +%s) || return 1
  remaining=$((7 - days))
  end=$(date -v+"${remaining}"d -v0H -v0M -v0S +%s 2>/dev/null || date -d "$week + 7 days 00:00:00" +%s) || return 1
  jq -nc --argjson ih "$ih" --argjson itar "$itar" --argjson have_ih "$have_ih" --argjson have_itar "$have_itar" '{roles:({} + (if $have_ih then {ih:{confirmed:$ih}} else {} end) + (if $have_itar then {itar:{confirmed:$itar}} else {} end))}' |
    "$here/window-write.sh" --topic "$week" "$now" "$week_start" "$end" >/dev/null 2>&1
}
while :; do
  touch "$state/role-watch.heartbeat" || role_log 'heartbeat update failed'
  hour=$((10#$(date +%H)))
  if (( hour >= 7 && hour < 22 )); then
    update_topic || role_log 'topic lookup or window update failed'
    "$here/role-refresh.sh" "$check" >/dev/null 2>&1 || role_log 'Primary lookup failed'
    "$start" >/dev/null 2>&1 || role_log 'Oncall launcher failed'
  fi
  (( once )) && exit 0
  sleep 1800 || role_log 'role watcher sleep failed'
done
