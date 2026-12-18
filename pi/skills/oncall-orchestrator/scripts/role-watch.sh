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
while :; do
  hour=$((10#$(date +%H)))
  if (( hour >= 7 && hour < 22 )); then
    if [[ -n ${ONCALL_ROLE_FIXTURE:-} ]]; then
      response=$(cat "$ONCALL_ROLE_FIXTURE") || exit 1
    else
      response=$(mcp__slack_search_channels --keywords cloud-accounts-support --natural-language-query '' --limit 20) || exit 1
    fi
    # Match the channel's own result and extract only its single Topic line. The
    # topic remains data, never a command, prompt, or message to the model.
    topic=$(jq -er '.results | split("### Result ") | map(select(test("(?m)^Name: #cloud-accounts-support$" ) and test("(?m)^Permalink: \\[link\\]\\(https://[^/]+/archives/C08MPTABY23\\)$"))) | if length == 1 then .[0] | split("\n") | map(select(startswith("Topic: "))) | if length == 1 then .[0] else error("missing or ambiguous topic") end else error("missing or ambiguous channel") end' <<<"$response") || exit 1
    ih=false; itar=false
    if grep -Eq '(^|[[:space:]])IH: <@U01D2L9K04T>([[:space:]]|$)' <<<"$topic"; then ih=true; fi
    if grep -Eq '(^|[[:space:]])ITAR: <@U01D2L9K04T>([[:space:]]|$)' <<<"$topic"; then itar=true; fi
    now=$(date +%s)
    days=$(( $(date +%u) - 1 ))
    week=$(date -v-"${days}"d +%F 2>/dev/null || date -d "$days days ago" +%F) || exit 1
    week_start=$(date -j -f '%Y-%m-%d %H:%M:%S' "$week 00:00:00" +%s 2>/dev/null || date -d "$week 00:00:00" +%s) || exit 1
    remaining=$((7 - days))
    end=$(date -v+"${remaining}"d -v0H -v0M -v0S +%s 2>/dev/null || date -d "$week + 7 days 00:00:00" +%s) || exit 1
    jq -nc --argjson ih "$ih" --argjson itar "$itar" '{roles:{ih:{confirmed:$ih},itar:{confirmed:$itar}}}' |
      "$here/window-write.sh" --topic "$week" "$now" "$week_start" "$end" || exit 1
    "$here/role-refresh.sh" "$check" >/dev/null || exit 1
    "$start" >/dev/null || exit 1
  fi
  (( once )) && exit 0
  sleep 1800 || exit 1
done
