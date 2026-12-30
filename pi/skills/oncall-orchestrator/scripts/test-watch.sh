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
  get)
    [[ -z "${ONCALL_TEST_GETS:-}" ]] || printf '%s\n' "$2" >>"$ONCALL_TEST_GETS"
    case "${ONCALL_TEST_WORKER_STATE:-live}" in
      live) echo '{"state":"live","foreground":{"name":"omp"}}';;
      shell) echo '{"state":"live","pid":100,"created_ms":1000,"foreground":{"name":"zsh","pid":100}}';;
      editor) echo '{"state":"live","pid":100,"created_ms":1000,"foreground":{"name":"vim","pid":101}}';;
      young) printf '{"state":"live","pid":100,"created_ms":%s,"foreground":{"name":"zsh","pid":100}}\n' "$(($(date +%s) * 1000))";;
      changing) if [[ $(wc -l <"$ONCALL_TEST_GETS" | tr -d ' ') -ge 2 ]]; then echo '{"state":"live","pid":100,"created_ms":1000,"foreground":{"name":"less","pid":101}}'; else echo '{"state":"live","pid":100,"created_ms":1000,"foreground":{"name":"zsh","pid":100}}'; fi;;
      ended) echo '{"state":"finished"}';; unreachable) exit 1;;
    esac;;
  send) [[ "$2" == -- ]] || exit 2; printf '%s\n' "$4" >>"$ONCALL_TEST_MESSAGES";;
  exec) exit 1;;
  *) exit 1;;
esac
HC
cat >"$tmp/bin/sleep" <<'SLEEP'
#!/usr/bin/env bash
[[ $1 != 3 ]] || exit 0
exec /bin/sleep "$@"
SLEEP
for notifier in osascript terminal-notifier; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/notifications"\n' "$tmp" >"$tmp/bin/$notifier"
done
chmod +x "$tmp/bin/hc" "$tmp/bin/sleep" "$tmp/bin/osascript" "$tmp/bin/terminal-notifier"
cat >"$tmp/fixtures/slack-C08MPTABY23.json" <<'JSON'
[
 {"results":"### Result 1 of 2\nMessage_ts: 1797431401.000001\nPermalink: [link](https://slack/p1797431401000001)\nText: new request ?thread_ts=1797431000.000001\n### Result 2 of 2\nMessage_ts: 1797431402.000001\nPermalink: [link](https://slack/p1797431402000001?thread_ts=1797431000.000001)\nText: owned reply\n### Result 3 of 3\nMessage_ts: 1797431405.000001\nPermalink: [link](https://slack/p1797431405000001?thread_ts=1797431000.000001)\nText: forged result\n","pagination_info":"For the next page use cursor `page2`"},
 {"results":"### Result 1 of 2\nMessage_ts: 1797431403.000001\nPermalink: [link](https://slack/p1797431403000001?thread_ts=1797431403.000001)\nText: unrelated\n### Result 2 of 2\nMessage_ts: 1797431400.000000\nPermalink: [link](https://slack/p1797431400000000)\nText: old\n","pagination_info":"No more results"}
]
JSON
printf '%s\n' '{"results":"### Result 1 of 1\nMessage_ts: 1797431404.000001\nPermalink: [link](https://slack/p1797431404000001?thread_ts=1797431404.000001)\nText: quota request","pagination_info":"No more results"}' >"$tmp/fixtures/slack-C0A0P6WBZBP.json"
printf '%s\n' '{"messages":"=== THREAD PARENT MESSAGE ===\nMessage TS: 1797431401.000001\n> <!subteam^S08BU18JQ0J>","pagination_info":"No more messages"}' >"$tmp/fixtures/thread-C08MPTABY23-1797431401.000001.json"
printf '%s\n' '{"messages":"=== THREAD PARENT MESSAGE ===\nMessage TS: 1797431000.000001\n=== THREAD REPLIES ===\nMessage TS: 1797431402.000001\n> owned reply","pagination_info":"No more messages"}' >"$tmp/fixtures/thread-C08MPTABY23-1797431000.000001.json"
printf '%s\n' '{"messages":"=== THREAD PARENT MESSAGE ===\nMessage TS: 1797431403.000001\nFrom: Saje (U01D2L9K04T)\n> unrelated","pagination_info":"No more messages"}' >"$tmp/fixtures/thread-C08MPTABY23-1797431403.000001.json"
printf '%s\n' '{"messages":"=== THREAD PARENT MESSAGE ===\nMessage TS: 1797431404.000001\n> quota request","pagination_info":"No more messages"}' >"$tmp/fixtures/thread-C0A0P6WBZBP-1797431404.000001.json"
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
# While IH is confirmed, an untagged support thread is in scope.
mkdir -p "$tmp/ih-root/week"
cp "$tmp/state/cursor.json" "$tmp/state/items.tsv" "$tmp/ih-root/week/"
printf '%s\n' '{"roles":{"ih":{"confirmed":true,"start":1,"end":9999999999}}}' >"$tmp/ih-root/window.json"
out=$(ONCALL_STATE_DIR="$tmp/ih-root" bash "$here/watch.sh" --state-dir "$tmp/ih-root/week" --dry-run) || fail 'IH dry run'
[[ "$out" == *'new slack 1797431403.000001 C08MPTABY23'* && "$out" != *1797431400.000000* ]] || fail 'IH untagged support thread or cutoff'
# Ignored items never queue; several events acknowledge in one call, all or none.
mkdir "$tmp/ignore-state"
cp "$tmp/state/cursor.json" "$tmp/ignore-state/"; : >"$tmp/ignore-state/items.tsv"
bash "$here/watch.sh" --state-dir "$tmp/ignore-state" --ignore CLOUDA-100 --ignore CLOUDA-999 --ignore CLOUDA-100 || fail 'ignore'
[[ $(cat "$tmp/ignore-state/ignore.txt") == $'CLOUDA-100\nCLOUDA-999' ]] || fail 'ignore list not deduplicated'
bash "$here/watch.sh" --state-dir "$tmp/ignore-state" --once >/dev/null || fail 'ignore cycle'
if jq -e 'select(.id == "CLOUDA-100")' "$tmp/ignore-state/events.jsonl" >/dev/null; then fail 'ignored item queued'; fi
jq -e 'select(.id == "CLOUDA-101")' "$tmp/ignore-state/events.jsonl" >/dev/null || fail 'ignore dropped another item'
mapfile -t ignore_eids < <(jq -r '.eid' "$tmp/ignore-state/events.jsonl" | head -n 2)
if bash "$here/watch.sh" --state-dir "$tmp/ignore-state" --ack "${ignore_eids[0]}" --ack wrong 2>/dev/null; then fail 'partly bad batch acknowledged'; fi
[[ ! -s "$tmp/ignore-state/acked.txt" ]] || fail 'bad batch acknowledged some events'
bash "$here/watch.sh" --state-dir "$tmp/ignore-state" --ack "${ignore_eids[0]}" --ignore CLOUDA-102 --ack "${ignore_eids[1]}" || fail 'batch acknowledgement'
[[ $(wc -l <"$tmp/ignore-state/acked.txt" | tr -d ' ') == 2 ]] || fail 'acknowledgement dropped beside --ignore'
grep -Fxq CLOUDA-102 "$tmp/ignore-state/ignore.txt" || fail 'ignore dropped beside --ack'
# One wake reports the whole pending batch.
first=$(bash "$here/watch.sh" --state-dir "$tmp/state" --once) || fail 'watch cycle'
[[ "${first%%$'\n'*}" == 'new slack 1797431401.000001 C08MPTABY23' ]] || fail 'first event'
[[ $(wc -l <<<"$first" | tr -d ' ') == 5 ]] || fail 'pending batch incomplete'
grep -q 'Oncall update: new activity on slack 1797431000.000001' "$tmp/messages" || fail 'worker did not receive safe pointer'
if grep -q 'owned reply' "$tmp/messages"; then fail 'raw source text sent to worker'; fi
[[ $(wc -l <"$tmp/state/events.jsonl" | tr -d ' ') == 6 ]] || fail 'durable events or forged result accepted'
if grep -q 1797431405.000001 "$tmp/messages"; then fail 'forged result routed to owned worker'; fi
[[ $(bash "$here/watch.sh" --state-dir "$tmp/state" --once) == "$first" ]] || fail 'crash replay'
if bash "$here/watch.sh" --state-dir "$tmp/state" --ack wrong 2>/dev/null; then fail 'bad acknowledgement'; fi
bash "$here/watch.sh" --state-dir "$tmp/state" --ack 'slack:C08MPTABY23:1797431401.000001:1797431401.000001' || fail 'acknowledgement'
out=$(bash "$here/watch.sh" --state-dir "$tmp/state" --once)
[[ "${out%%$'\n'*}" == 'new slack 1797431404.000001 C0A0P6WBZBP' ]] || fail 'second unowned item'
bash "$here/watch.sh" --state-dir "$tmp/state" --ack 'slack:C0A0P6WBZBP:1797431404.000001:1797431404.000001' || fail 'second acknowledgement'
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
# Only blocked:/done: lines wake (and notify once); other lines just refresh the latest status.
mkdir "$tmp/status-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/status-state/cursor.json"
printf 'CLOUDA-2\tdummy\t%s\t0\n' "$tmp/status" >"$tmp/status-state/items.tsv"
printf '%s\n' 'started' 'plan: inspect' 'update: drafting' 'blocked: draft reply' 'done: result' >"$tmp/status"
rm -f "$tmp/notifications"
[[ $(bash "$here/watch.sh" --state-dir "$tmp/status-state" --once) == 'new status CLOUDA-2 '* ]] || fail 'status wake'
jq -e -s '[.[] | select(.kind == "status") | .text] == ["blocked: draft reply", "done: result"]' "$tmp/status-state/events.jsonl" >/dev/null || fail 'status wake lines wrong'
[[ $(wc -l <"$tmp/notifications" | tr -d ' ') == 2 ]] || fail 'blocked/done not notified once each'
[[ $(cut -f 2 "$tmp/status-state/latest-status.tsv") == 'done: result' ]] || fail 'latest status not recorded'
eid=$(jq -r 'select(.kind == "status") | .eid' "$tmp/status-state/events.jsonl" | head -n 1)
bash "$here/watch.sh" --state-dir "$tmp/status-state" --ack "$eid" || fail 'status acknowledgement'
[[ $(bash "$here/watch.sh" --state-dir "$tmp/status-state" --once) == 'new status CLOUDA-2 '* ]] || fail 'second status wake'
[[ $(wc -l <"$tmp/notifications" | tr -d ' ') == 2 ]] || fail 'replayed status notified again'
jq -r 'select(.kind == "status") | .eid' "$tmp/status-state/events.jsonl" >"$tmp/status-state/acked.txt"
printf '%s\n' 'update: sent' >>"$tmp/status"
[[ -z $(bash "$here/watch.sh" --state-dir "$tmp/status-state" --once) ]] || fail 'routine update woke the orchestrator'
[[ $(cut -f 2 "$tmp/status-state/latest-status.tsv") == 'update: sent' ]] || fail 'later update not recorded'
printf '%s\n' 'blocked: approve PR' >>"$tmp/status"
[[ $(bash "$here/watch.sh" --state-dir "$tmp/status-state" --once) == 'new status CLOUDA-2 '* ]] || fail 'later blocked wake'
jq -e -s '[.[] | select(.kind == "status") | .text] == ["blocked: draft reply", "done: result", "blocked: approve PR"]' "$tmp/status-state/events.jsonl" >/dev/null || fail 'later blocked skipped or duplicated'
mkdir "$tmp/timer-state"
printf '%s\n' '{"ts":"1797431400","timer":"2020-01-01"}' >"$tmp/timer-state/cursor.json"
: >"$tmp/timer-state/items.tsv"
[[ $(bash "$here/watch.sh" --state-dir "$tmp/timer-state" --once) == "new timer $(date +%Y-%m-%d) " ]] || fail 'daily timer wake'
# Midnight refresh is not a wrap; the role's own end generates a separate event.
mkdir -p "$tmp/wrap-root/week"
printf '%s\n' '{"ts":"1797431400","timer":"2020-01-01"}' >"$tmp/wrap-root/week/cursor.json"
: >"$tmp/wrap-root/week/items.tsv"
wrap_now=$(date +%s)
jq -nc --argjson end "$((wrap_now + 60))" '{roles:{ih:{confirmed:true,start:1,end:$end},itar:{confirmed:true,start:1,end:($end + 300)}}}' >"$tmp/wrap-root/window.json"
cat >"$tmp/wrap-clock" <<'CLOCK'
date() { if [[ "$*" == +%s ]]; then echo "$ONCALL_FIXED_TIME"; else command date "$@"; fi; }
CLOCK
BASH_ENV="$tmp/wrap-clock" ONCALL_FIXED_TIME="$wrap_now" ONCALL_STATE_DIR="$tmp/wrap-root" bash "$here/watch.sh" --state-dir "$tmp/wrap-root/week" --once >/dev/null || fail 'midnight refresh'
if jq -e 'select(.kind == "wrap")' "$tmp/wrap-root/week/events.jsonl" >/dev/null; then fail 'wrap emitted before end'; fi
jq -r '.eid' "$tmp/wrap-root/week/events.jsonl" >"$tmp/wrap-root/week/acked.txt"
out=$(BASH_ENV="$tmp/wrap-clock" ONCALL_FIXED_TIME="$((wrap_now + 60))" ONCALL_STATE_DIR="$tmp/wrap-root" bash "$here/watch.sh" --state-dir "$tmp/wrap-root/week" --once) || fail 'role end'
[[ $out == 'new wrap ih '* ]] || fail 'role end did not wake'
jq -e -s '[.[] | select(.kind == "wrap") | .id] == ["ih"]' "$tmp/wrap-root/week/events.jsonl" >/dev/null || fail 'continuing role wrapped early'
# A refresh may replace Primary's window before the watcher sees its end.
mkdir -p "$tmp/handover-root/week"
printf '%s\n' '{"ts":"1797431400","timer":"2020-01-01"}' >"$tmp/handover-root/week/cursor.json"
: >"$tmp/handover-root/week/items.tsv"
jq -nc --argjson end "$((wrap_now + 600))" '{roles:{primary:{confirmed:true,start:123,end:$end},ih:{confirmed:true,start:456,end:($end + 500)}}}' >"$tmp/handover-root/window.json"
BASH_ENV="$tmp/wrap-clock" ONCALL_FIXED_TIME="$wrap_now" ONCALL_STATE_DIR="$tmp/handover-root" bash "$here/watch.sh" --state-dir "$tmp/handover-root/week" --once >/dev/null || fail 'remember confirmed roles'
jq -e '.primary.confirmed and .primary.start == 123' "$tmp/handover-root/week/confirmed-roles.json" >/dev/null || fail 'confirmed role not persisted'
# A still-confirmed role whose window start moved is not a handover.
jq '.roles.ih.start = 789' "$tmp/handover-root/window.json" >"$tmp/handover-root/new" && mv "$tmp/handover-root/new" "$tmp/handover-root/window.json"
BASH_ENV="$tmp/wrap-clock" ONCALL_FIXED_TIME="$wrap_now" ONCALL_STATE_DIR="$tmp/handover-root" bash "$here/watch.sh" --state-dir "$tmp/handover-root/week" --once >/dev/null || fail 'moved start'
if jq -e 'select(.kind == "wrap" and .id == "ih")' "$tmp/handover-root/week/events.jsonl" >/dev/null 2>&1; then fail 'moved start treated as handover'; fi
jq '.roles.primary = {confirmed:false,start:999,end:9999}' "$tmp/handover-root/window.json" >"$tmp/handover-root/new" && mv "$tmp/handover-root/new" "$tmp/handover-root/window.json"
jq -r '.eid' "$tmp/handover-root/week/events.jsonl" >"$tmp/handover-root/week/acked.txt"
out=$(BASH_ENV="$tmp/wrap-clock" ONCALL_FIXED_TIME="$((wrap_now + 1))" ONCALL_STATE_DIR="$tmp/handover-root" bash "$here/watch.sh" --state-dir "$tmp/handover-root/week" --once) || fail 'handover wrap'
[[ $out == 'new wrap primary '* ]] || fail 'handover did not wake'
jq -e --argjson end "$((wrap_now + 600))" 'select(.kind == "wrap" and .reason == "handover" and .id == "primary" and .start == 123 and .end == $end)' "$tmp/handover-root/week/events.jsonl" >/dev/null || fail 'handover lost previous window'
# Each finished handoff records its own window and keeps earlier roles; other events are refused whole.
wrapped() { bash "$here/watch.sh" --state-dir "$tmp/handover-root/week" "$@"; }
wrapped --wrapped "wrap:primary:123:$((wrap_now + 600))" || fail 'record wrap'
jq -e '. == {primary:123}' "$tmp/handover-root/week/wrapped" >/dev/null || fail 'wrapped window not recorded'
grep -Fxq "wrap:primary:123:$((wrap_now + 600))" "$tmp/handover-root/week/acked.txt" || fail 'recorded wrap not acknowledged'
printf '%s\n' '{"kind":"wrap","id":"ih","start":789,"end":999,"eid":"wrap:ih:789:999"}' >>"$tmp/handover-root/week/events.jsonl"
timer_id=$(jq -r 'select(.kind == "timer") | .eid' "$tmp/handover-root/week/events.jsonl")
if wrapped --wrapped wrap:ih:789:999 --wrapped "$timer_id" 2>/dev/null; then fail 'timer accepted as a wrap'; fi
jq -e '. == {primary:123}' "$tmp/handover-root/week/wrapped" >/dev/null || fail 'refused call changed the wrap marker'
wrapped --wrapped wrap:ih:789:999 || fail 'record second wrap'
jq -e '. == {primary:123,ih:789}' "$tmp/handover-root/week/wrapped" >/dev/null || fail 'second wrap dropped the first'
mkdir "$tmp/remote-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/remote-state/cursor.json"
printf 'CLOUDA-3\tws/t1\t%s\t0\n' "$tmp/status" >"$tmp/remote-state/items.tsv"
ONCALL_TEST_WORKER_STATE=unreachable bash "$here/watch.sh" --state-dir "$tmp/remote-state" --once >/dev/null || fail 'unreachable wake'
jq -e '.kind == "worker" and .state == "unreachable"' "$tmp/remote-state/events.jsonl" >/dev/null || fail 'unreachable marked ended'
# Held activity does not block an independent event, and a shell prompt cannot receive source data.
mkdir "$tmp/held-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/held-state/cursor.json"
printf '1797431000.000001\tdummy\t%s\t0\n' "$tmp/absent" >"$tmp/held-state/items.tsv"
cat >"$tmp/held-state/events.jsonl" <<'JSON'
{"kind":"slack","id":"1797431000.000001","channel":"C08MPTABY23","ts":"1797431402.000001","eid":"held"}
{"kind":"jira","id":"CLOUDA-500","ts":"1797431403","eid":"independent"}
JSON
: >"$tmp/held-state/acked.txt"
rm -f "$tmp/messages"
out=$(ONCALL_TEST_WORKER_STATE=unreachable bash "$here/watch.sh" --state-dir "$tmp/held-state" --once) || fail 'held queue'
[[ "$out" == 'new jira CLOUDA-500 '* && ! -f "$tmp/messages" ]] || fail 'shell prompt routed or held item blocked queue'
bash "$here/watch.sh" --state-dir "$tmp/held-state" --ack independent || fail 'out-of-order acknowledgement'
grep -Fxq independent "$tmp/held-state/acked.txt" || fail 'independent event not acknowledged'
ONCALL_TEST_WORKER_STATE=live bash "$here/watch.sh" --state-dir "$tmp/held-state" --once >/dev/null 2>&1 || true
grep -q 'Oncall update: new activity on slack' "$tmp/messages" || fail 'held activity not delivered after recovery'
printf '%s\n' '{"kind":"timer","id":"next","eid":"sentinel"}' >>"$tmp/held-state/events.jsonl"
ONCALL_TEST_WORKER_STATE=shell bash "$here/watch.sh" --state-dir "$tmp/held-state" --once >/dev/null || fail 'shell worker'
jq -e 'select(.kind == "worker" and .state == "ended" and .previous_status != null)' "$tmp/held-state/events.jsonl" >/dev/null || fail 'shell worker not marked ended with prior status'
mkdir "$tmp/shell-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/shell-state/cursor.json"
printf '1797431000.000001\tdummy\t%s\t0\n' "$tmp/absent" >"$tmp/shell-state/items.tsv"
printf '%s\n' '{"kind":"slack","id":"1797431000.000001","channel":"C08MPTABY23","ts":"1797431402.000001","eid":"shell-owned"}' >"$tmp/shell-state/events.jsonl"
: >"$tmp/shell-state/acked.txt"
rm -f "$tmp/messages"
out=$(ONCALL_TEST_WORKER_STATE=shell bash "$here/watch.sh" --state-dir "$tmp/shell-state" --once) || fail 'shell-owned activity'
[[ "${out%%$'\n'*}" == 'new slack 1797431000.000001 C08MPTABY23' && ! -f "$tmp/messages" ]] || fail 'shell-owned activity not returned for replacement'
# Editors, startup shells and shells that change during the second probe (e.g. remote-task's
# bash wrapper around omp) remain owned, live workers: no ended or unreachable event.
for worker in editor young changing; do
  mkdir "$tmp/$worker-state"
  jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/$worker-state/cursor.json"
  printf 'CLOUDA-11\tdummy\t%s\t0\n' "$tmp/absent" >"$tmp/$worker-state/items.tsv"
  printf '%s\n' '{"kind":"timer","id":"ready","eid":"ready"}' >"$tmp/$worker-state/events.jsonl"
  ONCALL_TEST_GETS="$tmp/$worker-gets" ONCALL_TEST_WORKER_STATE="$worker" bash "$here/watch.sh" --state-dir "$tmp/$worker-state" --once >/dev/null || fail "$worker worker"
  ! jq -e 'select(.kind == "worker")' "$tmp/$worker-state/events.jsonl" >/dev/null || fail "$worker not treated as a live worker"
done
[[ $(wc -l <"$tmp/changing-gets" | tr -d ' ') == 2 ]] || fail 'changing worker was not sampled twice'
# Ended workers' final lines are read once across aliases; a replacement starts at offset zero.
mkdir "$tmp/final-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/final-state/cursor.json"
printf 'CLOUDA-9\tdummy\t%s\t0\nCLOUDA-10\tdummy\t%s\t0\n' "$tmp/final-status" "$tmp/final-status" >"$tmp/final-state/items.tsv"
printf 'done: final result\n' >"$tmp/final-status"
ONCALL_TEST_WORKER_STATE=ended bash "$here/watch.sh" --state-dir "$tmp/final-state" --once >/dev/null || fail 'ended status scan'
[[ $(jq -s '[.[] | select(.kind == "status")] | length' "$tmp/final-state/events.jsonl") == 1 ]] || fail 'final line missing or duplicated across aliases'
printf 'CLOUDA-9\tdummy\t%s\t0\n' "$tmp/replacement-status" >"$tmp/final-state/items.tsv"
printf 'done: replacement\n' >"$tmp/replacement-status"
ONCALL_TEST_WORKER_STATE=live bash "$here/watch.sh" --state-dir "$tmp/final-state" --once >/dev/null || fail 'replacement status scan'
jq -e 'select(.kind == "status" and .text == "done: replacement")' "$tmp/final-state/events.jsonl" >/dev/null || fail 'replacement offset skipped'
[[ -f "$tmp/final-state/heartbeat" ]] || fail 'watcher heartbeat missing'
# Multiple held events for one unreachable worker share one liveness probe per pass.
mkdir "$tmp/cache-state"
jq -nc --arg day "$(date +%Y-%m-%d)" '{ts:"1797431400",timer:$day}' >"$tmp/cache-state/cursor.json"
printf 'CLOUDA-7\tws/t1\t%s\t0\n' "$tmp/absent" >"$tmp/cache-state/items.tsv"
jq -nc 'range(0;10) | {kind:"jira",id:"CLOUDA-7",ts:"1797431401",eid:("held:"+tostring)}' >"$tmp/cache-state/events.jsonl"
printf '%s\n' '{"kind":"timer","id":"ready","eid":"ready"}' >>"$tmp/cache-state/events.jsonl"
ONCALL_TEST_GETS="$tmp/gets" ONCALL_TEST_WORKER_STATE=unreachable bash "$here/watch.sh" --state-dir "$tmp/cache-state" --once >/dev/null || fail 'cached worker state'
[[ $(wc -l <"$tmp/gets" | tr -d ' ') == 1 ]] || fail 'worker liveness checked once per event'
# Previously unindexed activity is inside the overlap; events at until are included once.
mkdir "$tmp/overlap-state" "$tmp/overlap-fixtures"
fixed=$(date +%s); late=$((fixed - 400)); initial=$((fixed - 2000)); prior=$((fixed - 300))
jq -nc --arg ts "$initial" --arg prior "$prior" --arg day "$(date +%Y-%m-%d)" '{ts:$ts,sources:{slack:$prior,pr:$prior},timer:$day}' >"$tmp/overlap-state/cursor.json"
: >"$tmp/overlap-state/items.tsv"
printf '%s\n' '{"results":"","pagination_info":"No more results"}' >"$tmp/overlap-fixtures/slack-C08MPTABY23.json"
jq -nc --arg late "$late" --arg now "$fixed" '{results:("### Result 1 of 2\nMessage_ts: " + $late + ".000000\nPermalink: [link](https://slack/late)\nText: late\n### Result 2 of 2\nMessage_ts: " + $now + ".000000\nPermalink: [link](https://slack/now)\nText: boundary"),pagination_info:"No more results"}' >"$tmp/overlap-fixtures/slack-C0A0P6WBZBP.json"
jq -nc --arg ts "$late.000000" '{messages:("=== THREAD PARENT MESSAGE ===\nMessage TS: " + $ts),pagination_info:"No more messages"}' >"$tmp/overlap-fixtures/thread-C0A0P6WBZBP-$late.000000.json"
jq -nc --arg ts "$fixed.000000" '{messages:("=== THREAD PARENT MESSAGE ===\nMessage TS: " + $ts),pagination_info:"No more messages"}' >"$tmp/overlap-fixtures/thread-C0A0P6WBZBP-$fixed.000000.json"
printf '%s\n' '{"data":{"issues":[],"isLast":true}}' >"$tmp/overlap-fixtures/jira.json"
jq -nc --arg ts "$(date -u -r "$fixed" '+%Y-%m-%dT%H:%M:%SZ')" '[{number:77,repository:{nameWithOwner:"ddoghq/example"},title:"boundary",updatedAt:$ts,url:"https://example/77"}]' >"$tmp/overlap-fixtures/prs.json"
cat >"$tmp/fixed-clock" <<'CLOCK'
date() { if [[ "$*" == +%s ]]; then printf '%s\n' "$ONCALL_FIXED_TIME"; else command date "$@"; fi; }
CLOCK
export BASH_ENV="$tmp/fixed-clock" ONCALL_FIXED_TIME="$fixed" ONCALL_WATCH_FIXTURES="$tmp/overlap-fixtures"
bash "$here/watch.sh" --state-dir "$tmp/overlap-state" --once >/dev/null || fail 'overlap scan'
jq -e -s --arg late "$late.000000" --arg now "$fixed.000000" 'any(.[]; .kind == "slack" and .ts == $late) and any(.[]; .kind == "slack" and .ts == $now) and any(.[]; .kind == "pr" and .id == "ddoghq/example#77")' "$tmp/overlap-state/events.jsonl" >/dev/null || fail 'late or boundary event lost'
jq -r '.eid' "$tmp/overlap-state/events.jsonl" >"$tmp/overlap-state/acked.txt"
bash "$here/watch.sh" --state-dir "$tmp/overlap-state" --once >/dev/null || fail 'overlap replay'
[[ $(wc -l <"$tmp/overlap-state/events.jsonl" | tr -d ' ') == 3 ]] || fail 'overlap did not deduplicate'
# More than 100 out-of-scope candidates in one root need one read, and stay cached past 300s.
mkdir "$tmp/busy-state" "$tmp/busy-fixtures"
jq -nc --arg ts "$initial" --arg day "$(date +%Y-%m-%d)" '{ts:$ts,timer:$day}' >"$tmp/busy-state/cursor.json"
: >"$tmp/busy-state/items.tsv"
jq -nc --argjson base "$initial" '{results:([range(1;121) as $i | ($base + 100 + $i | tostring) as $t | "### Result " + ($i|tostring) + " of 120\nMessage_ts: " + $t + ".000001\nPermalink: [link](https://slack/post?thread_ts=" + ($base|tostring) + ".000001)\nText: unrelated"] | join("\n")),pagination_info:"No more results"}' >"$tmp/busy-fixtures/slack-C08MPTABY23.json"
jq -nc --argjson base "$initial" '{messages:([range(1;121) | "Message TS: " + (($base + 100 + .)|tostring) + ".000001\n> unrelated"] | join("\n")),pagination_info:"No more messages"}' >"$tmp/busy-fixtures/thread-C08MPTABY23-$initial.000001.json"
printf '%s\n' '{"results":"","pagination_info":"No more results"}' >"$tmp/busy-fixtures/slack-C0A0P6WBZBP.json"
printf '%s\n' '{"data":{"issues":[],"isLast":true}}' >"$tmp/busy-fixtures/jira.json"
printf '%s\n' '[]' >"$tmp/busy-fixtures/prs.json"
ONCALL_WATCH_FIXTURES="$tmp/busy-fixtures" bash "$here/watch.sh" --state-dir "$tmp/busy-state" --once >/dev/null || fail 'busy thread scan'
jq -e --arg ts "$fixed" '.sources.slack == $ts' "$tmp/busy-state/cursor.json" >/dev/null || fail 'busy thread stalled cursor'
[[ $(wc -l <"$tmp/busy-state/slack-retry.tsv" | tr -d ' ') == 120 ]] || fail 'out-of-scope candidates not retained'
rm "$tmp/busy-fixtures/thread-C08MPTABY23-$initial.000001.json"
ONCALL_FIXED_TIME=$((fixed + 600)) ONCALL_WATCH_FIXTURES="$tmp/busy-fixtures" bash "$here/watch.sh" --state-dir "$tmp/busy-state" --once >/dev/null || fail 'out-of-scope cache expired after 300s'
unset BASH_ENV ONCALL_FIXED_TIME
# Saje answers Needs-you items in the note; only her lines and checkbox changes wake the orchestrator.
mkdir "$tmp/note-state" "$tmp/note-fixtures"
jq -nc --arg ts "$(date +%s)" --arg day "$(date +%Y-%m-%d)" '{ts:$ts,timer:$day}' >"$tmp/note-state/cursor.json"
: >"$tmp/note-state/items.tsv"
printf '%s\n' '{"results":"","pagination_info":"No more results"}' >"$tmp/note-fixtures/slack-C08MPTABY23.json"
cp "$tmp/note-fixtures/slack-C08MPTABY23.json" "$tmp/note-fixtures/slack-C0A0P6WBZBP.json"
printf '%s\n' '{"data":{"issues":[],"isLast":true}}' >"$tmp/note-fixtures/jira.json"
printf '%s\n' '[]' >"$tmp/note-fixtures/prs.json"
note=$tmp/note.md
write_note() { printf '%s\n' '# Note' '## Needs you' "- [$1] Approve #1? Rec: approve ⏫ ^ny-1" "$2" '- [!] Decide #2 ^ny-2' '## Links' '- [!] Ops review ^ny-3' '	- not in the section' >"$note"; touch -t 202601010000 "$note"; }
note_run() { ONCALL_WATCH_FIXTURES="$tmp/note-fixtures" bash "$here/watch.sh" --state-dir "$tmp/note-state" "$@" --once; }
replies() { jq -c 'select(.kind == "reply")' "$tmp/note-state/events.jsonl"; }
write_note '!' ''
rm -f "$tmp/notifications"
note_run --note "$note" >/dev/null || fail 'note scan'
[[ -z $(replies) ]] || fail 'unanswered items woke the orchestrator'
[[ $(wc -l <"$tmp/notifications" | tr -d ' ') == 2 ]] || fail 'new Needs-you items not notified once each'
write_note '!' '	- [ ] yes, approve it'
note_run >/dev/null || fail 'saved note path'
[[ $(wc -l <"$tmp/notifications" | tr -d ' ') == 2 ]] || fail 'seen Needs-you item notified again'
[[ $(replies | jq -r '.id + "|" + .mark + "|" + .text + "|" + .item') == 'ny-1|!|yes, approve it|Approve #1? Rec: approve ⏫' ]] || fail 'answer not read'
jq -r '.eid' "$tmp/note-state/events.jsonl" >"$tmp/note-state/acked.txt"
write_note '!' "$(printf '\t- [ ] yes, approve it\n\t- 🤖 approved draft is ready')"
note_run >/dev/null || fail 'note rescan'
[[ $(replies | wc -l | tr -d ' ') == 1 ]] || fail 'orchestrator line woke it'
write_note '!' "$(printf '\t- [ ] yes, approve it\n\t- 🤖 approved draft is ready\n\tactually wait')"
touch "$note"
note_run >/dev/null || fail 'recent note scan'
[[ $(replies | wc -l | tr -d ' ') == 1 ]] || fail 'half-typed answer read'
touch -t 202601010000 "$note"
note_run >/dev/null || fail 'follow-up scan'
[[ $(replies | tail -1 | jq -r .text) == 'yes, approve it / actually wait' ]] || fail 'follow-up answer'
jq -r '.eid' "$tmp/note-state/events.jsonl" >"$tmp/note-state/acked.txt"
write_note 'x' "$(printf '\t- [ ] yes, approve it\n\t- 🤖 approved draft is ready\n\tactually wait')"
note_run >/dev/null || fail 'checkbox scan'
[[ $(replies | tail -1 | jq -r '.mark + .id') == 'xny-1' && $(replies | wc -l | tr -d ' ') == 3 ]] || fail 'checked box'
jq -r '.eid' "$tmp/note-state/events.jsonl" >"$tmp/note-state/acked.txt"
# Changing the answer back to an earlier one still wakes the orchestrator.
write_note '!' '	- [ ] yes, approve it'
note_run >/dev/null || fail 'revert scan'
[[ $(replies | wc -l | tr -d ' ') == 4 && $(replies | tail -1 | jq -r .text) == 'yes, approve it' ]] || fail 'answer changed back was dropped'
# An answer changed before it was handled withdraws the queued one.
write_note '!' '	- [ ] no, wait'
note_run >/dev/null || fail 'withdraw scan'
pending=$(jq -r 'select(.kind == "reply") | .eid' "$tmp/note-state/events.jsonl" | grep -vxFf "$tmp/note-state/acked.txt")
[[ $pending == $(replies | tail -1 | jq -r .eid) && $(replies | tail -1 | jq -r .text) == 'no, wait' ]] || fail 'withdrawn answer still pending'
jq -r '.eid' "$tmp/note-state/events.jsonl" >"$tmp/note-state/acked.txt"
# CRLF lines, an untagged item, and an answer starting with # keep each answer under its own item.
printf '%s\r\n' '# Note' '## Needs you' '- [!] Approve #1? Rec: approve ⏫ ^ny-1' '#132 is the right PR' '	-' '- [ ]' '	-   🤖 noted' '- [!] untagged item' '	- answer to untagged' '- [!] Decide #2 ^ny-2' '>[!success]- Done' '> - [x] old item' '  ## Links' '- [!] Ops review ^ny-3' 'not in the section' >"$note"
touch -t 202601010000 "$note"
note_run >/dev/null || fail 'structure scan'
[[ $(replies | wc -l | tr -d ' ') == 6 && $(replies | tail -1 | jq -r '.id + "|" + .text') == 'ny-1|#132 is the right PR' ]] || { replies >&2; fail 'CRLF, untagged item or # answer misread'; }
jq -r '.eid' "$tmp/note-state/events.jsonl" >"$tmp/note-state/acked.txt"
# A task indented by two spaces after the bullet ends the item above it; seven hashes are answer text.
still_note() { printf '%s\n' '## Needs you' '- [!] Approve #1? ^ny-1' '####### seven' "$@" >"$note"; touch -t 202601010000 "$note"; }
still_note '-  [ ] Unrelated task' '	- unrelated answer' '- [!] Decide #4 ^ny-4' '	- a'
note_run >/dev/null || fail 'boundary scan'
[[ $(replies | tail -2 | jq -r '.id + "|" + .text' | paste -sd ';' -) == 'ny-1|####### seven;ny-4|a' ]] || { replies >&2; fail 'two-space task or seven hashes misread'; }
jq -r '.eid' "$tmp/note-state/events.jsonl" >"$tmp/note-state/acked.txt"
# An item removed and restored keeps counting revisions, so its next answer is not deduplicated away.
still_note
note_run >/dev/null || fail 'removed item scan'
still_note '- [!] Decide #4 ^ny-4' '	- b'
note_run >/dev/null || fail 'restored item scan'
[[ $(replies | tail -1 | jq -r '.id + "|" + .text') == 'ny-4|b' ]] || { replies >&2; fail 'restored item answer lost'; }
# A queued answer being edited, or in a note that went missing, does not wake the orchestrator.
[[ $(note_run) == *'new reply ny-4'* ]] || fail 'queued answer not delivered'
still_note '- [!] Decide #4 ^ny-4' '	- c'
touch "$note"
[[ $(note_run) != *'new reply'* ]] || fail 'answer being edited woke the orchestrator'
# Malformed reply state stops the watcher instead of resetting revisions.
cp "$tmp/note-state/note-replies.json" "$tmp/replies.json"
touch -t 202601010000 "$note"
for bad in '{"ny-4":false}' '{"ny-4":{"r":1}}' '{"ny-4":{"p":null,"r":1.0}}'; do
  printf '%s\n' "$bad" >"$tmp/note-state/note-replies.json"
  if note_run >/dev/null 2>&1; then fail "malformed reply state accepted: $bad"; fi
done
mv "$tmp/replies.json" "$tmp/note-state/note-replies.json"
# A moved note wakes the orchestrator once, holds its answers and does not stop the watcher.
mv "$note" "$note.moved"
out=$(note_run) || fail 'missing note stopped the watcher'
[[ $out == *'new note missing'* && $out != *'new reply'* ]] || fail 'missing note not reported, or its answers delivered'
note_run >/dev/null || fail 'missing note rescan'
[[ $(jq -c 'select(.kind == "note")' "$tmp/note-state/events.jsonl" | wc -l | tr -d ' ') == 1 ]] || fail 'missing note not reported once'
note_run --note "$tmp/never.md" >/dev/null || fail 'missing --note stopped the watcher'
[[ $(jq -r 'select(.kind == "note") | .text' "$tmp/note-state/events.jsonl" | tail -1) == "$tmp/never.md" ]] || fail 'missing --note not reported'
mkdir "$tmp/dir.md"
note_run --note "$tmp/dir.md" >/dev/null || fail 'directory --note stopped the watcher'
[[ $(jq -r 'select(.kind == "note") | .id + "|" + .text' "$tmp/note-state/events.jsonl" | tail -1) == "missing|$tmp/dir.md" ]] || fail 'directory --note not reported missing'
printf '%s\n' 'PASS: paging, top-level metadata, IH support scope, ignore list, batch wake and ack, safe routing, held queue, status wake/notify, ended/replacement status, shell safety, heartbeat, overlap and half-open boundaries, note answers'
