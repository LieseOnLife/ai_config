#!/usr/bin/env bash
# Deterministic watcher regression tests; all state and commands live in a scratch directory.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/fixtures" "$tmp/state" "$tmp/bin"
export ONCALL_WATCH_FIXTURES="$tmp/fixtures" ONCALL_TEST_MESSAGES="$tmp/messages"
export PATH="$tmp/bin:$PATH"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/state/cursor.json"
printf '1797431000.000001\tdummy\t%s\t1797431400\n' "$tmp/status" >"$tmp/state/items.tsv"
cat >"$tmp/bin/hc" <<'HC'
#!/usr/bin/env bash
case "$1" in
  get) case "${ONCALL_TEST_WORKER_STATE:-live}" in live) echo '{"state":"live"}';; ended) echo '{"state":"finished"}';; unreachable) exit 1;; esac;;
  send) printf '%s\n' "$3" >>"$ONCALL_TEST_MESSAGES";;
  exec) exit 1;;
  *) exit 1;;
esac
HC
chmod +x "$tmp/bin/hc"
cat >"$tmp/fixtures/slack-C08MPTABY23.json" <<'JSON'
[
 {"results":"### Result 1 of 2\nMessage_ts: 1797431401.000001\nPermalink: [link](https://slack/p1797431401000001?thread_ts=1797431401.000001)\nText: new request\n### Result 2 of 2\nMessage_ts: 1797431402.000001\nPermalink: [link](https://slack/p1797431402000001?thread_ts=1797431000.000001)\nText: owned reply\n","pagination_info":"For the next page use cursor `page2`"},
 {"results":"### Result 1 of 2\nMessage_ts: 1797431403.000001\nPermalink: [link](https://slack/p1797431403000001?thread_ts=1797431403.000001)\nText: unrelated\n### Result 2 of 2\nMessage_ts: 1797431400.000000\nPermalink: [link](https://slack/p1797431400000000)\nText: old\n","pagination_info":"No more results"}
]
JSON
printf '%s\n' '{"results":"### Result 1 of 1\nMessage_ts: 1797431404.000001\nPermalink: [link](https://slack/p1797431404000001?thread_ts=1797431404.000001)\nText: quota request","pagination_info":"No more results"}' >"$tmp/fixtures/slack-C0A0P6WBZBP.json"
printf '%s\n' '{"messages":"parent: <!subteam^S08BU18JQ0J>","pagination_info":"No more messages"}' >"$tmp/fixtures/thread-C08MPTABY23-1797431401.000001.json"
printf '%s\n' '{"messages":"=== THREAD PARENT MESSAGE ===\nFrom: Saje (U01D2L9K04T)\n> unrelated","pagination_info":"No more messages"}' >"$tmp/fixtures/thread-C08MPTABY23-1797431403.000001.json"
printf '%s\n' '{"data":{"issues":[{"key":"CLOUDA-100","fields":{"summary":"request","updated":"2026-12-16T10:00-0500"}},{"key":"CLOUDA-101","fields":{"summary":"boundary","updated":"2026-12-16T09:30-0500"}}],"isLast":true}}' >"$tmp/fixtures/jira.json"
printf '%s\n' '[{"number":42,"repository":{"nameWithOwner":"ddoghq/example"},"title":"review","updatedAt":"2026-12-16T15:01:00Z","url":"https://example/42"}]' >"$tmp/fixtures/prs.json"
fail() { echo "FAIL: $*" >&2; exit 1; }
before=$(cat "$tmp/state/cursor.json")
out=$(bash "$here/watch.sh" --state-dir "$tmp/state" --dry-run) || fail 'dry run'
[[ "$out" == *'would route slack 1797431000.000001 to dummy'* ]] || fail 'owned routing'
[[ "$out" == *'new slack 1797431401.000001 C08MPTABY23'* ]] || fail 'old group mention'
[[ "$out" != *1797431403.000001* && "$out" != *1797431400.000000* ]] || fail 'scope or exclusive cutoff'
[[ "$out" == *'new slack 1797431404.000001 C0A0P6WBZBP'* && "$out" == *'new jira CLOUDA-100'* && "$out" == *'new jira CLOUDA-101'* && "$out" == *'new pr ddoghq/example#42'* ]] || fail 'quota, Jira boundary or PR'
[[ $(cat "$tmp/state/cursor.json") == "$before" && ! -e "$tmp/messages" ]] || fail 'dry-run mutated state'
first=$(bash "$here/watch.sh" --state-dir "$tmp/state" --once) || fail 'watch cycle'
[[ "$first" == 'new slack 1797431401.000001 C08MPTABY23' ]] || fail 'first event'
grep -q 'owned reply' "$tmp/messages" || fail 'worker did not receive reply'
[[ $(wc -l <"$tmp/state/events.jsonl" | tr -d ' ') == 6 ]] || fail 'durable events'
[[ $(bash "$here/watch.sh" --state-dir "$tmp/state" --once) == "$first" ]] || fail 'crash replay'
if bash "$here/watch.sh" --state-dir "$tmp/state" --ack slack wrong 2>/dev/null; then fail 'bad acknowledgement'; fi
bash "$here/watch.sh" --state-dir "$tmp/state" --ack slack 1797431401.000001 || fail 'acknowledgement'
[[ $(bash "$here/watch.sh" --state-dir "$tmp/state" --once) == 'new slack 1797431404.000001 C0A0P6WBZBP' ]] || fail 'second unowned item'
bash "$here/watch.sh" --state-dir "$tmp/state" --ack slack 1797431404.000001 || fail 'second acknowledgement'
[[ $(bash "$here/watch.sh" --state-dir "$tmp/state" --once) == 'new jira CLOUDA-100 '* ]] || fail 'remaining queue'
# A later Slack page fails: the Slack cursor cannot advance, nor can partial events be persisted.
mkdir "$tmp/failure-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/failure-state/cursor.json"
: >"$tmp/failure-state/items.tsv"
jq '.[0:1]' "$tmp/fixtures/slack-C08MPTABY23.json" >"$tmp/first-page.json"
mv "$tmp/first-page.json" "$tmp/fixtures/slack-C08MPTABY23.json"
if bash "$here/watch.sh" --state-dir "$tmp/failure-state" --once 2>/dev/null; then fail 'missing later page succeeded'; fi
jq -e '.sources.slack == null and .ts == "1797431400"' "$tmp/failure-state/cursor.json" >/dev/null || fail 'failed page advanced cursor'
[[ ! -s "$tmp/failure-state/events.jsonl" ]] || fail 'partial page persisted events'
# Status lines and a daily timer wake even before another source is queried.
mkdir "$tmp/status-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/status-state/cursor.json"
printf 'CLOUDA-2\tdummy\t%s\t0\n' "$tmp/status" >"$tmp/status-state/items.tsv"
printf '%s\n' 'started' 'blocked: draft reply' 'done: result' >"$tmp/status"
[[ $(bash "$here/watch.sh" --state-dir "$tmp/status-state" --once) == 'new status CLOUDA-2 '* ]] || fail 'status wake'
jq -e -s '[.[] | select(.kind == "status")] | length == 2' "$tmp/status-state/events.jsonl" >/dev/null || fail 'status lines missing'
bash "$here/watch.sh" --state-dir "$tmp/status-state" --ack status CLOUDA-2 || fail 'status acknowledgement'
[[ $(bash "$here/watch.sh" --state-dir "$tmp/status-state" --once) == 'new status CLOUDA-2 '* ]] || fail 'second status wake'
mkdir "$tmp/timer-state"
printf '%s\n' '{"ts":"1797431400","timer":"2020-01-01"}' >"$tmp/timer-state/cursor.json"
: >"$tmp/timer-state/items.tsv"
[[ $(bash "$here/watch.sh" --state-dir "$tmp/timer-state" --once) == "new timer $(date +%Y-%m-%d) " ]] || fail 'daily timer wake'
mkdir "$tmp/remote-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/remote-state/cursor.json"
printf 'CLOUDA-3\tws/t1\t%s\t0\n' "$tmp/status" >"$tmp/remote-state/items.tsv"
ONCALL_TEST_WORKER_STATE=unreachable bash "$here/watch.sh" --state-dir "$tmp/remote-state" --once >/dev/null || fail 'unreachable wake'
jq -e '.kind == "worker" and .state == "unreachable"' "$tmp/remote-state/events.jsonl" >/dev/null || fail 'unreachable marked ended'
printf '%s\n' 'PASS: paging, failed-page cursor, exact cutoff, old mention, scope, owned delivery, Jira/PR, dry-run, two unowned items, crash replay, status, timer and unreachable worker'
