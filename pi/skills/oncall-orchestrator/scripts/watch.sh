#!/usr/bin/env bash
# Source in a subshell of an omp bash job, where the MCP builtins are available.
# Usage: (source watch.sh --state-dir DIR [--dry-run] [--once] [--interval SECONDS])
#        (source watch.sh --state-dir DIR --ack KIND ID)
# cursor.json: {"ts":"<initial Unix seconds>","sources":{...},"timer":"YYYY-MM-DD"}.
# events.jsonl is append-only; acked.txt contains event IDs, one per line.
# items.tsv: item ID, terminal address, status-file path, last-seen Unix timestamp (tab-separated).
# Fixtures: ONCALL_WATCH_FIXTURES=DIR, with slack-C08MPTABY23.json,
# slack-C0A0P6WBZBP.json, thread-<channel>-<root>.json, jira.json and prs.json.
# Slack fixtures contain the same results/messages and pagination_info fields as the MCP tools;
# Jira uses the MCP data envelope and PRs use the gh search array. Fixture pages may be arrays.
set -uo pipefail

state='' dry=0 once=0 interval=180 ack_kind='' ack_id=''
while (($#)); do
  case "$1" in
    --state-dir) state=${2:?}; shift 2;;
    --dry-run) dry=1; once=1; shift;;
    --once) once=1; shift;;
    --interval) interval=${2:?}; shift 2;;
    --ack) ack_kind=${2:?}; ack_id=${3:?}; shift 3;;
    *) echo "unknown argument: $1" >&2; exit 2;;
  esac
done
[[ -n "$state" && -r "$state/cursor.json" && "$interval" =~ ^[0-9]+$ ]] || {
  echo 'usage: watch.sh --state-dir DIR [--dry-run] [--once] [--interval SECONDS] | --ack KIND ID' >&2; exit 2;
}
cursor=$state/cursor.json
items=$state/items.tsv
[[ -f "$items" ]] || { echo "missing registry: $items" >&2; exit 2; }
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT

save_cursor() {
  local content=$1
  printf '%s\n' "$content" >"$state/.cursor.$$.tmp" && mv "$state/.cursor.$$.tmp" "$cursor"
}
# Event and acknowledgement files are created only outside dry-run.
events=$state/events.jsonl
acked=$state/acked.txt
offsets=$state/status-offsets.json
if (( ! dry )); then touch "$events" "$acked" || exit 1; fi
pending_event() {
  [[ -s "$events" ]] || return 0
  local acks=''
  [[ ! -f "$acked" ]] || acks=$(cat "$acked")
  jq -sc --arg acks "$acks" '($acks | split("\n")) as $done | [ .[] | select(.eid as $id | ($done | index($id) | not)) ][0] // empty' "$events"
}
if [[ -n "$ack_kind" ]]; then
  (( dry == 0 )) || { echo '--ack cannot be combined with --dry-run' >&2; exit 2; }
  event=$(pending_event) || exit 1
  jq -e --arg k "$ack_kind" --arg id "$ack_id" '.kind == $k and .id == $id' <<<"$event" >/dev/null || { echo 'ack does not match the pending event' >&2; exit 2; }
  jq -r '.eid' <<<"$event" >>"$acked" || exit 1
  exit 0
fi

# date is BSD on the laptop and GNU on workspaces.
epoch_date() {
  date -r "${1%%.*}" '+%Y-%m-%d' 2>/dev/null || date -d "@${1%%.*}" '+%Y-%m-%d'
}
previous_day() {
  date -j -v-1d -f '%Y-%m-%d' "$1" '+%Y-%m-%d' 2>/dev/null || date -d "$1 - 1 day" '+%Y-%m-%d'
}
to_epoch() {
  local value=$1 normalized
  normalized=$(printf '%s' "$value" | sed -E 's/\.[0-9]+//; s/Z$/+0000/; s/([+-][0-9][0-9]):([0-9][0-9])$/\1\2/; s/(T[0-9][0-9]:[0-9][0-9])([+-][0-9][0-9][0-9][0-9])$/\1:00\2/')
  date -j -f '%Y-%m-%dT%H:%M:%S%z' "$normalized" '+%s' 2>/dev/null || date -d "$value" '+%s'
}
fixture_page() {
  local file=$1 index=$2
  jq -ce --argjson n "$index" 'if type == "array" then .[$n] else if $n == 0 then . else null end end | select(. != null)' "$file"
}
next_page() { jq -r '.pagination_info // "" | capture("cursor `(?<c>[^`]+)`")?.c // empty' <<<"$1"; }

# MCP search emits markdown inside JSON; retain its message text for direct delivery.
parse_search() {
  local channel=$1 from=$2 until=$3
  jq -cr --arg ch "$channel" --argjson from "$from" --argjson until "$until" '
    .results | split("### Result ")[1:][] |
    . as $b |
    (try ($b | capture("Message_ts: (?<ts>[0-9]+\\.[0-9]+)").ts) catch empty) as $ts |
    select(($ts | tonumber) > $from and ($ts | tonumber) < $until) |
    select(($b | test("set the channel topic|This message was deleted"; "i")) | not) |
    (try ($b | capture("[?&]thread_ts=(?<root>[0-9]+\\.[0-9]+)").root) catch $ts) as $root |
    {kind:"slack",id:$root,channel:$ch,ts:$ts,text:$b}'
}
search_channel() {
  local channel=$1 day=$2 from=$3 until=$4 page=0 token='' response
  while :; do
    if [[ -n "${ONCALL_WATCH_FIXTURES:-}" ]]; then
      response=$(fixture_page "$ONCALL_WATCH_FIXTURES/slack-$channel.json" "$page") || return 1
    else
      local args=(--filters "in:<#$channel> after:$day" --natural-language-query '' --sort timestamp --include-bots --no-include-context --limit 20)
      [[ -z "$token" ]] || args+=(--cursor "$token")
      response=$(mcp__slack_search_public_and_private "${args[@]}") || return 1
    fi
    jq -e '.results | type == "string"' <<<"$response" >/dev/null || return 1
    parse_search "$channel" "$from" "$until" <<<"$response" >>"$tmp/slack" || return 1
    token=$(next_page "$response")
    [[ -n "$token" ]] || break
    page=$((page + 1))
  done
}
thread_in_scope() {
  local channel=$1 root=$2 page=0 token='' response all=''
  [[ "$channel" == C0A0P6WBZBP ]] && return 0
  while :; do
    if [[ -n "${ONCALL_WATCH_FIXTURES:-}" ]]; then
      response=$(fixture_page "$ONCALL_WATCH_FIXTURES/thread-$channel-$root.json" "$page") || return 2
    else
      local args=("$channel" "$root" --limit 1000)
      [[ -z "$token" ]] || args+=(--cursor "$token")
      response=$(mcp__slack_read_thread "${args[@]}") || return 2
    fi
    jq -e '.messages | type == "string"' <<<"$response" >/dev/null || return 2
    all+=$(jq -r '.messages' <<<"$response")
    token=$(next_page "$response")
    [[ -n "$token" ]] || break
    page=$((page + 1))
  done
  # Saje's root alone is not a reply; mentions may occur anywhere in the thread.
  [[ "$all" == *'<@U01D2L9K04T'* || "$all" == *S08BU18JQ0J* || "$all" == *S09FU66CT6C* || "$all" == *:govcloud:* ]] && return 0
  printf '%s\n' "$all" | awk '/=== THREAD REPLIES/ {replies=1} replies && /^From: / && /U01D2L9K04T/ {found=1} END {exit !found}'
}
fetch_jira() {
  local cutoff=$1 page=0 token='' response jql
  jql="((project = CLOUDA AND issuetype in (\"Cloud Account Request\", \"Cloud Access Request\")) OR (project = CAPA AND labels = quota-management)) AND updated >= \"$cutoff\" ORDER BY updated ASC"
  while :; do
    if [[ -n "${ONCALL_WATCH_FIXTURES:-}" ]]; then
      response=$(fixture_page "$ONCALL_WATCH_FIXTURES/jira.json" "$page") || return 1
    else
      local args=(datadoghq.atlassian.net "$jql" --maxResults 100 --fields summary --fields updated)
      [[ -z "$token" ]] || args+=(--nextPageToken "$token")
      response=$(mcp__atlassian_searchjiraissuesusingjql "${args[@]}") || return 1
    fi
    jq -e '.data.issues | type == "array"' <<<"$response" >/dev/null || return 1
    jq -c '.data.issues[] | {kind:"jira",id:.key,updated:.fields.updated,text:.fields.summary}' <<<"$response" >>"$tmp/other"
    token=$(jq -r '.data.nextPageToken // empty' <<<"$response")
    [[ -n "$token" ]] || break
    page=$((page + 1))
  done
}
fetch_prs() {
  local response token
  if [[ -n "${ONCALL_WATCH_FIXTURES:-}" ]]; then response=$(cat "$ONCALL_WATCH_FIXTURES/prs.json") || return 1
  else
    token=$(gh auth token -h github.com -u saje-liese_ddog) || return 1
    response=$(GH_TOKEN="$token" gh search prs --review-requested=@me --state=open --limit 1000 --json number,repository,title,updatedAt,url) || return 1
  fi
  jq -e 'type == "array" and length < 1000' <<<"$response" >/dev/null || return 1
  jq -c '.[] | {kind:"pr",id:(.repository.nameWithOwner + "#" + (.number|tostring)),updated:.updatedAt,text:.title,url:.url}' <<<"$response" >>"$tmp/other"
}
registry_row() { awk -F '\t' -v id="$1" '$1 == id {print; exit}' "$items"; }
set_seen() {
  local id=$1 seen=$2
  awk -F '\t' -v OFS='\t' -v id="$id" -v seen="$seen" '$1 == id {$4=seen} {print}' "$items" >"$state/.items.$$.tmp" && mv "$state/.items.$$.tmp" "$items"
}
emit() { jq -r '"new " + .kind + " " + .id + " " + (if .kind == "slack" then .channel else (.url // "") end)' <<<"$1"; }
append_event() {
  local event=$1 eid
  eid=$(jq -r '.eid' <<<"$event")
  if [[ -s "$events" ]] && jq -e --arg id "$eid" 'select(.eid == $id)' "$events" >/dev/null; then return 0; fi
  if (( dry )); then printf '%s\n' "$event" >>"$tmp/dry-events"; else printf '%s\n' "$event" >>"$events"; fi
}
advance() {
  local source=$1 value=$2 doc
  (( dry )) && return 0
  doc=$(jq -c --arg s "$source" --arg v "$value" '.sources[$s] = $v' "$cursor") || return 1
  save_cursor "$doc"
}
worker_state() {
  local target=$1 info all
  if info=$(hc get "$target" --json </dev/null 2>/dev/null); then
    [[ $(jq -r '.state' <<<"$info") == live ]] && echo live || echo ended
    return
  fi
  if [[ "$target" == */* ]] && ! hc exec --on "${target%%/*}" --timeout 30 true </dev/null >/dev/null 2>&1; then echo unreachable; return; fi
  if ! all=$(hc ls --all --json </dev/null 2>/dev/null); then echo unreachable; return; fi
  if jq -e --arg target "$target" 'any(.terminals[]; .address == $target and .state == "live")' <<<"$all" >/dev/null; then echo unreachable; else echo ended; fi
}
status_scan() {
  local id target status seen rest state_name content count handled number line event doc
  while IFS=$'\t' read -r id target status seen rest; do
    [[ -n "$id" && -n "$target" && "$target" != handoff ]] || continue
    state_name=$(worker_state "$target")
    if [[ "$state_name" != live ]]; then
      event=$(jq -nc --arg id "$target" --arg item "$id" --arg status "$status" --arg state "$state_name" '{kind:"worker",id:$id,item:$item,state:$state,previous_status:$status,eid:("worker:"+$id+":"+$state)}')
      append_event "$event" || return 1
      continue
    fi
    if [[ "$target" == */* ]]; then
      # shellcheck disable=SC2016 # $1 belongs to the remote shell.
      content=$(hc exec --on "${target%%/*}" --timeout 30 sh -c 'cat "$1" 2>/dev/null; exit 0' _ "$status" </dev/null 2>/dev/null) || continue
    else content=$(cat "$status" 2>/dev/null || true)
    fi
    [[ -n "$content" ]] || continue
    count=$(printf '%s\n' "$content" | wc -l | tr -d ' ')
    handled=0
    [[ ! -f "$offsets" ]] || handled=$(jq -r --arg id "$id" '.[$id] // 0' "$offsets")
    (( handled <= count )) || handled=0
    number=$handled
    while IFS= read -r line; do
      number=$((number + 1))
      case "$line" in
        *blocked:*|*done:*)
          event=$(jq -nc --arg id "$id" --arg target "$target" --arg line "$line" --arg n "$number" '{kind:"status",id:$id,target:$target,text:$line,eid:("status:"+$target+":"+$id+":"+$n)}')
          append_event "$event" || return 1;;
      esac
    done < <(printf '%s\n' "$content" | tail -n +"$((handled + 1))")
    if (( ! dry )); then
      doc='{}'; [[ ! -f "$offsets" ]] || doc=$(cat "$offsets")
      jq -c --arg id "$id" --argjson n "$count" '.[$id] = $n' <<<"$doc" >"$state/.offsets.$$.tmp" && mv "$state/.offsets.$$.tmp" "$offsets" || return 1
    fi
  done <"$items"
}
deliver_pending() {
  local event id kind row target status seen ts text st
  local acks=''
  [[ ! -f "$acked" ]] || acks=$(cat "$acked")
  while IFS= read -r event; do
    id=$(jq -r '.id' <<<"$event"); kind=$(jq -r '.kind' <<<"$event")
    case "$kind" in slack|jira|pr) ;; *) continue;; esac
    row=$(registry_row "$id")
    [[ -n "$row" ]] || continue
    IFS=$'\t' read -r _id target status seen <<<"$row"
    [[ "$target" != handoff ]] || continue
    st=$(worker_state "$target")
    [[ "$st" == live ]] || continue
    ts=$(jq -r '.ts' <<<"$event")
    if [[ -z "${seen:-}" ]] || awk -v t="$ts" -v s="$seen" 'BEGIN {exit !(t > s)}'; then
      text=$(jq -r '"Oncall update " + .kind + " " + .id + ":\n" + .text' <<<"$event")
      hc send "$target" "$text" </dev/null >/dev/null || { echo "cannot route to $target" >&2; return 1; }
      set_seen "$id" "$ts" || return 1
    fi
    jq -r '.eid' <<<"$event" >>"$acked" || return 1
  done < <(jq -c --arg acks "$acks" '($acks | split("\n")) as $done | select(.eid as $id | ($done | index($id) | not))' "$events")
  event=$(pending_event) || return 1
  [[ -z "$event" ]] || { emit "$event"; return 2; }
  return 0
}

while :; do
  jq -e '(.ts | tonumber) >= 0' "$cursor" >/dev/null || { echo 'invalid cursor' >&2; exit 2; }
  : >"$tmp/dry-events"
  # Persist the daily timer and worker status before inspecting the pending queue.
  today=$(date '+%Y-%m-%d')
  last_day=$(jq -r '.timer // empty' "$cursor")
  if [[ -z "$last_day" ]]; then last_day=$(epoch_date "$(jq -r '.ts' "$cursor")"); fi
  if [[ "$today" != "$last_day" ]]; then
    event=$(jq -nc --arg d "$today" '{kind:"timer",id:$d,eid:("timer:"+$d)}')
    append_event "$event" || exit 1
    if (( ! dry )); then doc=$(jq -c --arg d "$today" '.timer = $d' "$cursor"); save_cursor "$doc" || exit 1; fi
  fi
  if (( ! dry )); then
    status_scan || exit 1
    deliver_pending; result=$?
    (( result == 2 )) && exit 0
    (( result == 0 )) || exit 1
  fi
  until=$(date '+%s')
  from=$(jq -r '.sources.slack // .ts' "$cursor")
  day=$(epoch_date "$from") || exit 1
  search_day=$(previous_day "$day") || exit 1
  : >"$tmp/slack"
  for channel in C08MPTABY23 C0A0P6WBZBP; do
    search_channel "$channel" "$search_day" "$from" "$until" || { echo "Slack search failed for $channel; cursor unchanged" >&2; exit 1; }
  done
  jq -sc 'group_by([.channel,.id])[] | sort_by(.ts | tonumber) | .[-1] + {text: (map(.text) | join("\n"))}' "$tmp/slack" >"$tmp/grouped"
  : >"$tmp/slack-events"
  while IFS= read -r event; do
    id=$(jq -r '.id' <<<"$event"); channel=$(jq -r '.channel' <<<"$event")
    row=$(registry_row "$id")
    if [[ -z "$row" ]]; then
      thread_in_scope "$channel" "$id"; result=$?
      (( result == 0 )) || { (( result == 1 )) && continue; echo "Slack thread read failed: $id; cursor unchanged" >&2; exit 1; }
    fi
    jq -c '. + {eid:("slack:" + .channel + ":" + .id + ":" + .ts)}' <<<"$event" >>"$tmp/slack-events"
  done <"$tmp/grouped"
  while IFS= read -r event; do append_event "$event" || exit 1; done <"$tmp/slack-events"
  advance slack "$until" || exit 1
  for source in jira pr; do
    from=$(jq -r --arg s "$source" '.sources[$s] // .ts' "$cursor")
    scan_from=$from; scan_until=$until; inclusive=0
    : >"$tmp/other"
    if [[ "$source" == jira ]]; then
      # Jira's MCP truncates updated to minutes. Process completed minutes only;
      # the boundary minute must be included when the next pass picks it up.
      scan_from=$(( ${from%%.*} / 60 * 60 )); scan_until=$(( until / 60 * 60 )); inclusive=1
      day=$(epoch_date "$scan_from") || exit 1
      fetch_jira "$day 00:00" || { echo 'Jira search failed; cursor unchanged' >&2; exit 1; }
    else fetch_prs || { echo 'PR search failed; cursor unchanged' >&2; exit 1; }
    fi
    : >"$tmp/source-events"
    while IFS= read -r event; do
      updated=$(jq -r '.updated' <<<"$event")
      timestamp=$(to_epoch "$updated") || { echo "invalid update timestamp: $updated" >&2; exit 1; }
      if awk -v t="$timestamp" -v f="$scan_from" -v u="$scan_until" -v inc="$inclusive" 'BEGIN {exit !((t > f || (inc && t == f)) && t < u)}'; then
        jq -c --arg ts "$timestamp" '. + {ts:$ts,eid:(.kind + ":" + .id + ":" + $ts)}' <<<"$event" >>"$tmp/source-events"
      fi
    done <"$tmp/other"
    while IFS= read -r event; do append_event "$event" || exit 1; done <"$tmp/source-events"
    advance "$source" "$scan_until" || exit 1
  done
  if (( ! dry )); then
    cycles=$(jq -r '(.cycles // 0) + 1' "$cursor")
    if (( cycles % 10 == 0 )); then
      event=$(jq -nc --arg n "$cycles" '{kind:"refresh",id:$n,eid:("refresh:"+$n)}')
      append_event "$event" || exit 1
    fi
    doc=$(jq -c --argjson n "$cycles" '.cycles = $n' "$cursor")
    save_cursor "$doc" || exit 1
  fi
  if (( dry )); then
    while IFS= read -r event; do
      id=$(jq -r '.id' <<<"$event"); row=$(registry_row "$id")
      if [[ -n "$row" ]]; then IFS=$'\t' read -r _id target _status _seen <<<"$row"; printf 'would route %s %s to %s\n' "$(jq -r '.kind' <<<"$event")" "$id" "$target"
      else emit "$event"; fi
    done <"$tmp/dry-events"
    exit 0
  fi
  deliver_pending; result=$?
  (( result == 2 )) && exit 0
  (( result == 0 )) || exit 1
  (( once )) && exit 0
  sleep "$interval"
done
