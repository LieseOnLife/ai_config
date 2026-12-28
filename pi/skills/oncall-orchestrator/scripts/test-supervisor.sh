#!/usr/bin/env bash
# Exercise the real supervisor and guarded launcher with a scratch home and stub Herdr.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" ONCALL_STATE_DIR="$tmp/oncall" AGENT_SUPERVISOR_STATE="$tmp/supervisor"
export AGENT_SUPERVISOR_ONCALL_START="$here/start.sh" ONCALL_OPEN_TAB="$tmp/bin/open-tab"
export ONCALL_TEST_ROOT="$tmp" PATH="$tmp/bin:$PATH"
mkdir -p "$HOME/.omp/agent" "$ONCALL_STATE_DIR" "$tmp/bin"
: >"$HOME/.omp/agent/orchestrator.yml"
export AGENT_SUPERVISOR_ONCALL_CHECK="$tmp/bin/role-check"
export AGENT_SUPERVISOR_ONCALL_REFRESH="$here/role-refresh.sh"
cat >"$tmp/bin/hc" <<'HC'
#!/usr/bin/env bash
case "$1" in
  ls) if [[ $* == *'workstreams.role=sentinel'* ]]; then if [[ -f "$ONCALL_TEST_ROOT/sentinel-live" ]]; then echo '{"terminals":[{"address":"t2","state":"live"}]}'; else echo '{"terminals":[]}'; fi; elif [[ ${ONCALL_TEST_PROJECT_LIVE:-0} == 1 && $* == *'workstreams.project=Oncall'* ]]; then echo '{"terminals":[{"address":"project1","state":"live"}]}'; elif [[ -f "$ONCALL_TEST_ROOT/live" ]]; then echo '{"terminals":[{"address":"t1","state":"live","status":"idle","turn":0}]}'; else echo '{"terminals":[]}'; fi;;
  get)
    fg=${ONCALL_TEST_FOREGROUND:-omp}; fgpid=101
    if [[ -n ${ONCALL_TEST_GETS:-} ]]; then
      printf '%s\n' "$2" >>"$ONCALL_TEST_GETS"
      if [[ ${ONCALL_TEST_SWITCH:-0} == 1 && $(wc -l <"$ONCALL_TEST_GETS" | tr -d ' ') -ge 2 ]]; then fg=vim; fi
    fi
    [[ $fg != zsh ]] || fgpid=100
    created=${ONCALL_TEST_CREATED_MS:-1000}
    if [[ ${ONCALL_TEST_YOUNG:-0} == 1 ]]; then created=$(($(date +%s) * 1000)); fi
    printf '{"address":"%s","state":"live","pid":100,"created_ms":%s,"status":{"state":"%s"},"foreground":{"name":"%s","pid":%s},"labels":{"workstreams.role":"orchestrator","workstreams.kind":"oncall"}}\n' "$2" "$created" "${ONCALL_TEST_STATUS:-idle}" "$fg" "$fgpid";;
  kill) printf '%s\n' "$2" >>"$ONCALL_TEST_ROOT/killed"; if [[ $2 == t2 ]]; then rm -f "$ONCALL_TEST_ROOT/sentinel-live"; else rm -f "$ONCALL_TEST_ROOT/live"; fi;;
  label) printf '%s\n' "$*" >>"$ONCALL_TEST_ROOT/labels";;
  send) [[ "$2" == -- ]] || exit 2; printf '%s\n' "$4" >>"$ONCALL_TEST_ROOT/nudges";;
  *) exit 1;;
esac
HC
cat >"$tmp/bin/open-tab" <<'LAUNCH'
#!/usr/bin/env bash
if [[ $* == *'Oncall roles'* ]]; then
  printf '%s\n' "$*" >>"$ONCALL_TEST_ROOT/sentinel-launches"
  touch "$ONCALL_TEST_ROOT/sentinel-live"
  echo 'host=herdr target=t2'
else
  printf '%s\n' "$*" >>"$ONCALL_TEST_ROOT/launches"
  touch "$ONCALL_TEST_ROOT/live"
  echo 'host=herdr target=t1'
fi
LAUNCH
cat >"$tmp/bin/workspaces" <<'WORKSPACES'
#!/usr/bin/env bash
exit 0
WORKSPACES
cat >"$tmp/bin/role-check" <<'ROLE'
#!/usr/bin/env bash
now=$(date +%s)
printf '%s\n' check >>"$ONCALL_TEST_ROOT/checks"
[[ ${ONCALL_TEST_CHECK_FAIL:-0} != 1 ]] || exit 1
jq -nc --argjson start "$((now - 60))" --argjson end "$((now + 600))" --argjson confirmed "${ONCALL_TEST_CONFIRMED:-true}" '{space:"Oncall",roles:{ih:{confirmed:$confirmed,start:$start,end:$end},primary:{confirmed:false,start:$start,end:$end}}}' >"$ONCALL_STATE_DIR/window.json"
ROLE
cat >"$tmp/clock" <<'DATE'
date() { case "$*" in +%u) echo "${ONCALL_TEST_DAY:-3}";; +%H) echo "${ONCALL_TEST_HOUR:-12}";; *) command date "$@";; esac; }
sleep() { [[ $1 != 3 ]] || return 0; command sleep "$@"; }
DATE
export BASH_ENV="$tmp/clock"
chmod +x "$tmp/bin/hc" "$tmp/bin/open-tab" "$tmp/bin/workspaces" "$tmp/bin/role-check"
fail() { echo "FAIL: $*" >&2; exit 1; }
now=$(date +%s)
export ONCALL_TEST_CREATED_MS=$(((now - 120) * 1000))
window() { jq -nc --argjson start "$1" --argjson end "$2" --argjson confirmed "$3" '{space:"Oncall",roles:{ih:{confirmed:$confirmed,start:$start,end:$end}}}' >"$ONCALL_STATE_DIR/window.json"; }
supervisor="$repo/pi/scripts/agent-supervisor.sh"
window "$((now - 60))" "$((now + 600))" true
out=$(bash "$supervisor" --dry-run) || fail 'dry run'
[[ "$out" == *'would start Oncall orchestrator'* && ! -e "$tmp/launches" ]] || fail 'dry run changed state'
out=$(bash "$supervisor") || fail 'active window'
[[ "$out" == *'Oncall started: t1'* ]] || fail 'active window did not start'
grep -q -- '--host herdr --agent omp' "$tmp/launches" || fail 'launcher flags'
grep -q 'label t1 workstreams.role=orchestrator workstreams.kind=oncall workstreams.project=Oncall' "$tmp/labels" || fail 'new terminal not labelled'
bash "$supervisor" >/dev/null || fail 'existing terminal'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 1 ]] || fail 'duplicate launch'
rm "$tmp/live"
if out=$(ONCALL_TEST_PROJECT_LIVE=1 bash "$here/start.sh" 2>&1); then fail 'other-kind project accepted'; fi
[[ "$out" == *'Oncall project slot held by non-Oncall orchestrator project1'* && ! -f "$tmp/live" ]] || fail 'different-kind conflict not reported'
touch "$tmp/live"
if out=$(ONCALL_TEST_PROJECT_LIVE=1 bash "$here/start.sh" 2>&1); then fail 'project conflict hidden by other Oncall terminal'; fi
[[ "$out" == *'Oncall project slot held by non-Oncall orchestrator project1'* ]] || fail 'simultaneous project conflict not reported'
rm "$tmp/live"
if out=$(ONCALL_TEST_PROJECT_LIVE=1 bash "$supervisor" 2>&1); then fail 'supervisor accepted project conflict'; fi
[[ "$out" == *'Oncall project slot held by non-Oncall orchestrator project1'* && ! -f "$tmp/live" ]] || fail 'supervisor omitted project conflict'
window "$((now - 600))" "$((now - 60))" true
bash "$supervisor" >/dev/null || fail 'expired window'
window "$((now - 60))" "$((now + 600))" false
bash "$supervisor" >/dev/null || fail 'unknown role'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 1 ]] || fail 'off-window launched'
window "$((now - 60))" "$((now + 600))" true
# An editor, young shell, or shell that becomes an editor is not killed.
touch "$tmp/live"
ONCALL_TEST_FOREGROUND=vim bash "$here/start.sh" >/dev/null || fail 'editor foreground'
ONCALL_TEST_FOREGROUND=zsh ONCALL_TEST_YOUNG=1 bash "$here/start.sh" >/dev/null || fail 'young shell'
ONCALL_TEST_FOREGROUND=zsh ONCALL_TEST_SWITCH=1 ONCALL_TEST_GETS="$tmp/switch-gets" bash "$here/start.sh" >/dev/null || fail 'shell changed to editor'
[[ ! -e "$tmp/killed" && $(wc -l <"$tmp/launches" | tr -d ' ') == 1 && $(wc -l <"$tmp/switch-gets" | tr -d ' ') == 2 ]] || fail 'occupied or changing terminal killed'
# An old shell observed twice is closed and replaced.
ONCALL_TEST_FOREGROUND=zsh ONCALL_TEST_GETS="$tmp/shell-gets" bash "$here/start.sh" >/dev/null || fail 'shell recovery'
[[ $(wc -l <"$tmp/shell-gets" | tr -d ' ') == 2 ]] || fail 'shell not sampled twice'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 2 ]] || fail 'shell did not relaunch'
grep -Fxq t1 "$tmp/killed" || fail 'shell was not killed'
# A previous lock file is harmless because flock is held by the kernel, not the path.
rm "$tmp/live"
touch "$ONCALL_STATE_DIR/start.lock"
bash "$supervisor" >/dev/null || fail 'kernel start guard'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 3 ]] || fail 'dead lock blocked the start'
# Killing a lock holder releases the guard; two waiting starters launch only once.
rm "$tmp/live"
mkfifo "$tmp/start-ready" "$tmp/start-hold"
/usr/bin/perl -MFcntl=:flock -e 'open my $f, ">>", shift or die; flock $f, LOCK_EX or die; open my $ready, ">", shift or die; print $ready "ready\n"; close $ready; open my $hold, "<", shift or die;' "$ONCALL_STATE_DIR/start.lock" "$tmp/start-ready" "$tmp/start-hold" &
start_holder=$!
read -r _ <"$tmp/start-ready"
bash "$here/start.sh" >"$tmp/starter1" & starter1=$!
bash "$here/start.sh" >"$tmp/starter2" & starter2=$!
kill -KILL "$start_holder"
wait "$start_holder" 2>/dev/null || true
wait "$starter1" || fail 'first guarded starter'
wait "$starter2" || fail 'second guarded starter'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 4 ]] || fail 'concurrent starters duplicated or failed'
# Missing morning window triggers one lookup and launches; a repeated pass is rate-limited.
rm -f "$tmp/live" "$tmp/checks" "$ONCALL_STATE_DIR/window.json" "$AGENT_SUPERVISOR_STATE/oncall-role-check"
bash "$supervisor" >/dev/null || fail 'startup without morning'
[[ -f "$tmp/live" && $(wc -l <"$tmp/checks" | tr -d ' ') == 1 ]] || fail 'role lookup did not launch'
rm "$tmp/live" "$ONCALL_STATE_DIR/window.json"
bash "$supervisor" >/dev/null || fail 'rate-limited lookup'
[[ ! -f "$tmp/live" && $(wc -l <"$tmp/checks" | tr -d ' ') == 1 ]] || fail 'lookup was not rate-limited'
# Weekend and late-evening checks run within the daily window; outside it they wait.
for day in 6 7; do
  for hour in 07 21; do
    rm -f "$tmp/live" "$ONCALL_STATE_DIR/window.json" "$AGENT_SUPERVISOR_STATE/oncall-role-check"
    before_checks=$(wc -l <"$tmp/checks" | tr -d ' ')
    ONCALL_TEST_DAY=$day ONCALL_TEST_HOUR=$hour bash "$supervisor" >/dev/null || fail 'weekend role lookup'
    [[ $(wc -l <"$tmp/checks" | tr -d ' ') == $((before_checks + 1)) ]] || fail 'weekend role lookup missing'
    rm -f "$tmp/live" "$ONCALL_STATE_DIR/window.json"
    ONCALL_TEST_DAY=$day ONCALL_TEST_HOUR=$hour bash "$supervisor" >/dev/null || fail 'weekend rate limit'
    [[ $(wc -l <"$tmp/checks" | tr -d ' ') == $((before_checks + 1)) ]] || fail 'weekend lookup not rate-limited'
  done
done
for hour in 06 22; do
  rm -f "$ONCALL_STATE_DIR/window.json" "$AGENT_SUPERVISOR_STATE/oncall-role-check"
  before_checks=$(wc -l <"$tmp/checks" | tr -d ' ')
  ONCALL_TEST_HOUR=$hour bash "$supervisor" >/dev/null || fail 'outside role-check hours'
  [[ $(wc -l <"$tmp/checks" | tr -d ' ') == "$before_checks" ]] || fail 'lookup outside role-check hours'
done
# Off-role result cannot launch; stale off-role windows do not cause lookups.
rm -f "$AGENT_SUPERVISOR_STATE/oncall-role-check"
ONCALL_TEST_CONFIRMED=false bash "$supervisor" >/dev/null || fail 'off-role lookup'
[[ ! -f "$tmp/live" ]] || fail 'off-role launched'
rm "$AGENT_SUPERVISOR_STATE/oncall-role-check"
touch -t "$(date -r "$((now - 8000))" +%Y%m%d%H%M.%S)" "$ONCALL_STATE_DIR/window.json"
before_checks=$(wc -l <"$tmp/checks" | tr -d ' ')
bash "$supervisor" >/dev/null || fail 'off-role stale window'
[[ $(wc -l <"$tmp/checks" | tr -d ' ') == "$before_checks" ]] || fail 'off-role window caused lookup'
# An ended Primary entry, even unconfirmed, is refreshed so a new Primary week starts without /morning.
rm -f "$AGENT_SUPERVISOR_STATE/oncall-role-check"
jq -nc --argjson end "$((now - 60))" '{space:"Oncall",roles:{primary:{confirmed:false,start:0,end:$end}}}' >"$ONCALL_STATE_DIR/window.json"
bash "$supervisor" >/dev/null || fail 'ended primary lookup'
[[ $(wc -l <"$tmp/checks" | tr -d ' ') == $((before_checks + 1)) ]] || fail 'ended unconfirmed Primary did not trigger a lookup'
# Expired confirmed roles are refreshed and allow mid-role recovery.
rm -f "$tmp/live" "$AGENT_SUPERVISOR_STATE/oncall-role-check"
window "$((now - 600))" "$((now - 1))" true
checks_before=$(wc -l <"$tmp/checks" | tr -d ' ')
bash "$supervisor" >/dev/null || fail 'mid-role recovery'
[[ -f "$tmp/live" && $(wc -l <"$tmp/checks" | tr -d ' ') == $((checks_before + 1)) ]] || fail 'expired role did not refresh and recover'
# A failing lookup cannot prevent restart in an otherwise valid window.
rm "$tmp/live" "$AGENT_SUPERVISOR_STATE/oncall-role-check"
window "$((now - 60))" "$((now + 600))" true
ONCALL_TEST_CHECK_FAIL=1 bash "$supervisor" >/dev/null 2>&1 || true
[[ -f "$tmp/live" ]] || fail 'failed role check blocked valid restart'
# A stale watcher in a live terminal receives one fixed nudge per hour.
week=$(date -v-2d +%F)
mkdir -p "$ONCALL_STATE_DIR/$week"
touch -t "$(date -r "$((now - 1000))" +%Y%m%d%H%M.%S)" "$ONCALL_STATE_DIR/$week/heartbeat"
ONCALL_TEST_STATUS=working bash "$supervisor" >/dev/null || fail 'busy heartbeat'
[[ ! -f "$tmp/nudges" ]] || fail 'busy orchestrator was nudged'
# Off role or wrapped, a stopped watcher is expected and gets no nudge. The grace period still starts.
rm -f "$AGENT_SUPERVISOR_STATE"/oncall-first-*
window "$((now - 60))" "$((now + 600))" false
bash "$supervisor" >/dev/null || fail 'off-role heartbeat'
compgen -G "$AGENT_SUPERVISOR_STATE/oncall-first-*" >/dev/null || fail 'off-role terminal not recorded'
window "$((now - 600))" "$((now - 60))" true
bash "$supervisor" >/dev/null || fail 'expired-window heartbeat'
window "$((now - 60))" "$((now + 600))" true
jq -nc --argjson start "$((now - 60))" '{ih:$start}' >"$ONCALL_STATE_DIR/$week/wrapped"
bash "$supervisor" >/dev/null || fail 'wrapped heartbeat'
rm "$ONCALL_STATE_DIR/$week/wrapped"
[[ ! -f "$tmp/nudges" ]] || fail 'inactive role was nudged'
# A watched role that ended or was handed over keeps its nudge until the handoff wraps, even after the
# week rolls over.
last_week=$(date -v-9d +%F)
mkdir -p "$ONCALL_STATE_DIR/$last_week"
jq -nc --argjson start "$((now - 600))" --argjson end "$((now - 60))" '{ih:{confirmed:true,start:$start,end:$end},itar:{confirmed:true,start:($start + 300),end:$end}}' >"$ONCALL_STATE_DIR/$last_week/confirmed-roles.json"
touch "$ONCALL_STATE_DIR/$last_week/heartbeat"
window "$((now - 600))" "$((now - 60))" true
bash "$supervisor" >/dev/null || fail 'handoff with a live watcher'
[[ ! -f "$tmp/nudges" ]] || fail 'live watcher nudged during handoff'
touch -t "$(date -r "$((now - 1000))" +%Y%m%d%H%M.%S)" "$ONCALL_STATE_DIR/$last_week/heartbeat"
for confirmed in true false; do
  window "$((now - 600))" "$((now - 60))" "$confirmed"
  bash "$supervisor" >/dev/null || fail 'unfinished handoff'
  [[ -f "$tmp/nudges" ]] || fail "unfinished handoff not nudged (confirmed=$confirmed)"
  rm "$tmp/nudges" "$AGENT_SUPERVISOR_STATE"/oncall-nudge-*
done
# IH wraps first. ITAR's handoff is still owed.
echo '{}' >"$ONCALL_STATE_DIR/$last_week/cursor.json"
: >"$ONCALL_STATE_DIR/$last_week/items.tsv"
jq -c 'to_entries[] | {kind:"wrap",id:.key,start:.value.start,eid:("wrap:" + .key)}' "$ONCALL_STATE_DIR/$last_week/confirmed-roles.json" >"$ONCALL_STATE_DIR/$last_week/events.jsonl"
bash "$here/watch.sh" --state-dir "$ONCALL_STATE_DIR/$last_week" --wrapped wrap:ih || fail 'record IH wrap'
bash "$supervisor" >/dev/null || fail 'second handoff'
[[ -f "$tmp/nudges" ]] || fail 'second handoff not nudged'
rm "$tmp/nudges" "$AGENT_SUPERVISOR_STATE"/oncall-nudge-*
bash "$here/watch.sh" --state-dir "$ONCALL_STATE_DIR/$last_week" --wrapped wrap:itar || fail 'record ITAR wrap'
bash "$supervisor" >/dev/null || fail 'finished handoff'
[[ ! -f "$tmp/nudges" ]] || fail 'finished handoff was nudged'
rm -r "${ONCALL_STATE_DIR:?}/$last_week"
window "$((now - 60))" "$((now + 600))" true
bash "$supervisor" >/dev/null || fail 'heartbeat nudge'
bash "$supervisor" >/dev/null || fail 'heartbeat rate limit'
[[ -f "$tmp/nudges" && $(wc -l <"$tmp/nudges" | tr -d ' ') == 1 ]] || fail 'stale watcher nudge not rate-limited'
# A wrapped role stays stopped, but a new window or another role can start in the same week.
rm "$tmp/live"
jq -nc --argjson start "$((now - 60))" '{ih:$start}' >"$ONCALL_STATE_DIR/$week/wrapped"
bash "$here/start.sh" >/dev/null || fail 'wrapped role'
[[ ! -f "$tmp/live" ]] || fail 'wrapped role restarted'
jq -nc --argjson start "$((now - 10))" --argjson end "$((now + 600))" '{roles:{primary:{confirmed:true,start:$start,end:$end}}}' >"$ONCALL_STATE_DIR/window.json"
bash "$here/start.sh" >/dev/null || fail 'different role after wrap'
[[ -f "$tmp/live" ]] || fail 'different role suppressed by wrap'
rm "$tmp/live"
# Primary's earlier window wrapped. IH's wrapped window began after Primary's new one, and must not hide it.
jq -nc --argjson primary "$((now - 7000))" --argjson ih "$((now - 5))" '{primary:$primary,ih:$ih}' >"$ONCALL_STATE_DIR/$week/wrapped"
bash "$here/start.sh" >/dev/null || fail 'later role window'
[[ -f "$tmp/live" ]] || fail 'later role window suppressed by wrap'
rm "$tmp/live" "$ONCALL_STATE_DIR/$week/wrapped"
# No launch is attempted without the installed overlay.
mv "$HOME/.omp/agent/orchestrator.yml" "$HOME/.omp/agent/config.backup"
if bash "$here/start.sh" >/dev/null 2>&1; then fail 'missing config accepted'; fi
[[ ! -f "$tmp/live" ]] || fail 'missing config launched'
mv "$HOME/.omp/agent/config.backup" "$HOME/.omp/agent/orchestrator.yml"
# Exercise the actual role-check publisher with a stubbed schedule API.
cat >"$tmp/bin/dd-auth" <<'DD'
#!/usr/bin/env bash
[[ ${ONCALL_TEST_DD_FAIL:-0} != 1 ]] || exit 1
printf '%s\n' '{"data":{"attributes":{"start":"2026-12-14T02:00:00Z","end":"2026-12-21T01:00:00Z"},"relationships":{"user":{"data":{"id":"a"}}}},"included":[{"id":"a","type":"users","attributes":{"email":"saje.liese@datadoghq.com"}}]}'
DD
chmod +x "$tmp/bin/dd-auth"
mkdir "$tmp/headless"
printf '%s\n' '{"space":"Oncall","roles":{"ih":{"confirmed":true,"start":1,"end":100},"itar":{"confirmed":true,"start":10,"end":100},"primary":{"confirmed":false,"start":10,"end":100}}}' >"$tmp/headless/window.json"
ONCALL_STATE_DIR="$tmp/headless" bash "$here/role-check.sh" || fail 'role publisher'
jq -e '.roles.ih.confirmed and .roles.ih.start == 1 and .roles.itar.confirmed and .roles.primary.confirmed' "$tmp/headless/window.json" >/dev/null || fail 'role merge or schedule lookup'
cp "$tmp/headless/window.json" "$tmp/headless-before.json"
if ONCALL_TEST_DD_FAIL=1 ONCALL_STATE_DIR="$tmp/headless" bash "$here/role-check.sh" >/dev/null 2>&1; then fail 'lookup failure accepted'; fi
cmp -s "$tmp/headless-before.json" "$tmp/headless/window.json" || fail 'failed lookup changed window'
# A successful handover clears an old confirmation without replacing another role.
mkdir "$tmp/morning"
jq -nc --argjson start "$((now - 60))" --argjson end "$((now + 600))" '{roles:{ih:{confirmed:true,start:$start,end:$end},primary:{confirmed:false,start:$start,end:$end}}}' >"$tmp/morning/window.json"
jq -nc --argjson start "$((now - 60))" --argjson end "$((now + 600))" '{roles:{ih:{confirmed:false,start:$start,end:$end}}}' | ONCALL_STATE_DIR="$tmp/morning" "$here/window-write.sh" || fail 'handover window update'
jq -e '.roles.ih.confirmed == false and .roles.primary.confirmed == false' "$tmp/morning/window.json" >/dev/null || fail 'handover confirmation remained active'
[[ -z $(ONCALL_STATE_DIR="$tmp/morning" bash "$here/start.sh" --dry-run) ]] || fail 'handover restarted Oncall'
# Refreshing a topic-only role with its first-confirmed time does not bypass wrapping.
mkdir "$tmp/morning/$week"
jq -nc --argjson start "$((now - 60))" '{ih:$start}' >"$tmp/morning/$week/wrapped"
jq -nc --argjson start "$((now - 60))" --argjson end "$((now + 600))" '{roles:{ih:{confirmed:true,start:$start,end:$end}}}' | ONCALL_STATE_DIR="$tmp/morning" "$here/window-write.sh" || fail 'topic refresh'
[[ -z $(ONCALL_STATE_DIR="$tmp/morning" bash "$here/start.sh" --dry-run) ]] || fail 'topic refresh bypassed wrap'
# A dead lock holder releases the kernel lock; concurrent writers retain both roles.
mkdir "$tmp/concurrent"
printf '%s\n' '{"space":"Oncall","roles":{}}' >"$tmp/concurrent/window.json"
mkfifo "$tmp/lock-ready" "$tmp/lock-hold"
/usr/bin/perl -MFcntl=:flock -e 'open my $lock, ">>", shift or die; flock $lock, LOCK_EX or die; open my $ready, ">", shift or die; print $ready "ready\n"; close $ready; open my $hold, "<", shift or die;' "$tmp/concurrent/window.lock" "$tmp/lock-ready" "$tmp/lock-hold" &
holder=$!
read -r _ <"$tmp/lock-ready"
printf '%s\n' '{"roles":{"ih":{"confirmed":true,"start":1,"end":100}}}' | ONCALL_STATE_DIR="$tmp/concurrent" "$here/window-write.sh" &
first_writer=$!
printf '%s\n' '{"roles":{"primary":{"confirmed":true,"start":2,"end":200}}}' | ONCALL_STATE_DIR="$tmp/concurrent" "$here/window-write.sh" &
second_writer=$!
kill -KILL "$holder"
wait "$holder" 2>/dev/null || true
wait "$first_writer" || fail 'first concurrent window writer'
wait "$second_writer" || fail 'second concurrent window writer'
jq -e '.roles.ih.start == 1 and .roles.primary.start == 2 and .space == "Oncall"' "$tmp/concurrent/window.json" >/dev/null || fail 'concurrent window update lost'
printf '%s\n' '{"roles":{"itar":{"confirmed":true,"start":3,"end":300}}}' | ONCALL_STATE_DIR="$tmp/concurrent" "$here/window-write.sh" || fail 'window lock after crash'
jq -e '.roles.ih.start == 1 and .roles.primary.start == 2 and .roles.itar.start == 3' "$tmp/concurrent/window.json" >/dev/null || fail 'kernel lock merge'
# The unattended role watcher parses only the fixed channel's Topic line.
mkdir -p "$tmp/roles" "$tmp/role-supervisor"
cat >"$tmp/bin/role-only" <<'ROLE_ONLY'
#!/usr/bin/env bash
printf '%s\n' check >>"$ONCALL_TEST_ROOT/role-checks"
[[ ${ONCALL_TEST_ROLE_FAIL:-0} != 1 ]]
ROLE_ONLY
cat >"$tmp/bin/start-only" <<'START_ONLY'
#!/usr/bin/env bash
printf '%s\n' start >>"$ONCALL_TEST_ROOT/role-starts"
[[ ${ONCALL_TEST_START_FAIL:-0} != 1 ]]
START_ONLY
chmod +x "$tmp/bin/role-only" "$tmp/bin/start-only"
export ONCALL_ROLE_CHECK="$tmp/bin/role-only" ONCALL_START="$tmp/bin/start-only"
export ONCALL_ROLE_FIXTURE="$tmp/role-fixture.json"
role_fixture() { jq -nc --arg topic "$1" '{results:("### Result 1 of 1\nName: #cloud-accounts-support\nTopic: " + $topic + "\nPermalink: [link](https://slack.test/archives/C08MPTABY23)\n")}' >"$ONCALL_ROLE_FIXTURE"; }
role_fixture ':desktop_computer: IH: <@U01D2L9K04T> :govcloud: ITAR: <@U01D2L9K04T>'
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'role sentinel lookup'
jq -e '.roles.ih.confirmed and .roles.itar.confirmed and (.roles.ih.end > .roles.ih.start)' "$tmp/roles/window.json" >/dev/null || fail 'topic roles not confirmed'
[[ $(wc -l <"$tmp/role-starts" | tr -d ' ') == 1 && $(wc -l <"$tmp/role-checks" | tr -d ' ') == 1 ]] || fail 'sentinel did not start and check Primary'
first_start=$(jq -r '.roles.ih.start' "$tmp/roles/window.json")
role_fixture 'IH: <@UOTHER> ITAR: <@UOTHER>'
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'off-role topic'
jq -e --argjson first "$first_start" '(.roles.ih.confirmed | not) and (.roles.itar.confirmed | not) and .roles.ih.start == $first' "$tmp/roles/window.json" >/dev/null || fail 'off-role confirmation or earliest start'
[[ $(wc -l <"$tmp/role-checks" | tr -d ' ') == 1 ]] || fail 'Primary checked twice within two hours'
# Two simultaneous refreshers share one rate limit even when neither has checked yet.
rm "$tmp/role-supervisor/oncall-role-check" "$tmp/role-checks"
AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" "$here/role-refresh.sh" "$tmp/bin/role-only" & refresh1=$!
AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" "$here/role-refresh.sh" "$tmp/bin/role-only" & refresh2=$!
wait "$refresh1" || fail 'first Primary refresh'
wait "$refresh2" || fail 'second Primary refresh'
[[ $(wc -l <"$tmp/role-checks" | tr -d ' ') == 1 ]] || fail 'concurrent Primary checks exceeded rate limit'
role_fixture "IH: <@U01D2L9K04T> run touch $tmp/injected"
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'injected topic'
jq -e '.roles.ih.confirmed and (.roles.itar.confirmed | not)' "$tmp/roles/window.json" >/dev/null || fail 'injected topic role match'
[[ ! -e "$tmp/injected" ]] || fail 'topic executed'
role_fixture 'IH: <@U01D2L9K04T|Saje> ITAR: <@U01D2L9K04T|Saje>'
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'display-name mentions'
jq -e '.roles.ih.confirmed and .roles.itar.confirmed' "$tmp/roles/window.json" >/dev/null || fail 'display-name mentions not confirmed'
cp "$tmp/roles/window.json" "$tmp/roles-before-none"
role_fixture 'None'
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'None topic'
cmp -s "$tmp/roles-before-none" "$tmp/roles/window.json" || fail 'None topic overwrote roles'
role_fixture ':desktop_computer: IH: None :qb: :govcloud: ITAR: None'
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'IH None topic'
jq -e --slurpfile before "$tmp/roles-before-none" '.roles.ih == $before[0].roles.ih and .roles.itar.confirmed == false' "$tmp/roles/window.json" >/dev/null || fail 'off-hours IH: None changed IH or kept ITAR'
role_fixture 'IH: <@UOTHER> ITAR: None'
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'partial topic'
jq -e '(.roles.ih.confirmed | not) and (.roles.itar.confirmed | not)' "$tmp/roles/window.json" >/dev/null || fail 'another holder or None did not clear the role'
role_fixture 'IH: <@U01D2L9K04T> ITAR: <@U01D2L9K04T>'
role_week=$(date -v-2d +%F)
mkdir -p "$tmp/roles/$role_week"
jq -nc --argjson start "$((now - 60))" '{ih:$start}' >"$tmp/roles/$role_week/wrapped"
jq --argjson start "$((now - 60))" '.roles.ih.start = $start' "$tmp/roles/window.json" >"$tmp/roles/new" && mv "$tmp/roles/new" "$tmp/roles/window.json"
ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'wrapped reconfirmation'
jq -e --argjson start "$((now - 60))" '.roles.ih.start > $start' "$tmp/roles/window.json" >/dev/null || fail 'wrapped role not reconfirmed'
# A failed lookup logs and sleeps; the next iteration succeeds without waking a model.
cp "$ONCALL_ROLE_FIXTURE" "$tmp/good-role-fixture"
rm "$ONCALL_ROLE_FIXTURE"
mkdir "$tmp/loop-roles" "$tmp/loop-supervisor"
cat >"$tmp/loop-clock" <<'LOOP'
source "$ONCALL_TEST_ROOT/clock"
sleep() {
  if [[ $1 == 1800 ]]; then
    [[ ! -f "$ONCALL_TEST_ROOT/loop-slept" ]] || exit 0
    touch "$ONCALL_TEST_ROOT/loop-slept"
    cp "$ONCALL_TEST_ROOT/good-role-fixture" "$ONCALL_ROLE_FIXTURE"
  else command sleep "$@"; fi
}
LOOP
start_count=$(wc -l <"$tmp/role-starts" | tr -d ' ')
BASH_ENV="$tmp/loop-clock" ONCALL_STATE_DIR="$tmp/loop-roles" AGENT_SUPERVISOR_STATE="$tmp/loop-supervisor" bash -c 'script=$1; shift; source "$script"' _ "$here/role-watch.sh" || fail 'role watcher retry loop'
grep -q 'topic lookup or window update failed' "$tmp/loop-roles/role-watch.log" || fail 'lookup failure not logged'
[[ -f "$tmp/loop-roles/role-watch.heartbeat" && $(wc -l <"$tmp/role-starts" | tr -d ' ') == $((start_count + 2)) ]] || fail 'watcher stopped after failure'
jq -e '.roles.ih.confirmed and .roles.itar.confirmed' "$tmp/loop-roles/window.json" >/dev/null || fail 'watcher did not recover'
rm "$tmp/loop-supervisor/oncall-role-check"
ONCALL_TEST_ROLE_FAIL=1 ONCALL_TEST_START_FAIL=1 ONCALL_STATE_DIR="$tmp/loop-roles" AGENT_SUPERVISOR_STATE="$tmp/loop-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'independent failures stopped watcher'
grep -q 'Primary lookup failed' "$tmp/loop-roles/role-watch.log" || fail 'Primary failure not logged'
grep -q 'Oncall launcher failed' "$tmp/loop-roles/role-watch.log" || fail 'launcher failure not logged'
rm "$ONCALL_ROLE_FIXTURE"
ONCALL_TEST_HOUR=06 ONCALL_STATE_DIR="$tmp/roles" AGENT_SUPERVISOR_STATE="$tmp/role-supervisor" bash -c 'source "$1" --once' _ "$here/role-watch.sh" || fail 'outside hours attempted lookup'
# The guarded sentinel launcher labels immediately, deduplicates, and replaces a shell.
export ONCALL_SENTINEL_BRIEF="$here/../sentinel-brief.md"
bash "$here/sentinel-start.sh" >/dev/null || fail 'sentinel launcher'
bash "$here/sentinel-start.sh" >/dev/null || fail 'sentinel deduplication'
[[ $(wc -l <"$tmp/sentinel-launches" | tr -d ' ') == 1 ]] || fail 'duplicate sentinel'
grep -q 'label t2 workstreams.role=sentinel workstreams.project=Oncall' "$tmp/labels" || fail 'sentinel labels'
ONCALL_TEST_FOREGROUND=vim bash "$here/sentinel-start.sh" >/dev/null || fail 'sentinel editor'
ONCALL_TEST_FOREGROUND=zsh ONCALL_TEST_YOUNG=1 bash "$here/sentinel-start.sh" >/dev/null || fail 'young sentinel'
ONCALL_TEST_FOREGROUND=zsh ONCALL_TEST_SWITCH=1 ONCALL_TEST_GETS="$tmp/sentinel-switch-gets" bash "$here/sentinel-start.sh" >/dev/null || fail 'sentinel shell changed to editor'
[[ $(wc -l <"$tmp/sentinel-launches" | tr -d ' ') == 1 && $(wc -l <"$tmp/sentinel-switch-gets" | tr -d ' ') == 2 ]] || fail 'live sentinel replaced'
# A stale active session gets one fixed nudge per hour, never a kill or duplicate.
touch -t "$(date -r "$((now - 4000))" +%Y%m%d%H%M.%S)" "$ONCALL_STATE_DIR/role-watch.heartbeat"
before_nudges=$(wc -l <"$tmp/nudges" | tr -d ' ')
ONCALL_TEST_CREATED_MS=$(((now - 7200) * 1000)) bash "$here/sentinel-start.sh" >/dev/null || fail 'stale sentinel nudge'
ONCALL_TEST_CREATED_MS=$(((now - 7200) * 1000)) bash "$here/sentinel-start.sh" >/dev/null || fail 'stale sentinel rate limit'
[[ $(wc -l <"$tmp/nudges" | tr -d ' ') == $((before_nudges + 1)) ]] || fail 'sentinel nudge not rate limited'
grep -Fxq 'Supervisor: the Oncall role watcher heartbeat is stale. Restart the role-watch job.' "$tmp/nudges" || fail 'sentinel nudge changed'
[[ $(wc -l <"$tmp/sentinel-launches" | tr -d ' ') == 1 ]] || fail 'stale active sentinel duplicated'
ONCALL_TEST_FOREGROUND=zsh ONCALL_TEST_GETS="$tmp/sentinel-gets" bash "$here/sentinel-start.sh" >/dev/null || fail 'dead sentinel replacement'
[[ $(wc -l <"$tmp/sentinel-gets" | tr -d ' ') == 2 ]] || fail 'sentinel shell not sampled twice'
[[ $(wc -l <"$tmp/sentinel-launches" | tr -d ' ') == 2 ]] || fail 'dead sentinel not relaunched'
grep -Fxq t2 "$tmp/killed" || fail 'dead sentinel not killed'
rm "$tmp/sentinel-live"
AGENT_SUPERVISOR_SENTINEL_START="$here/sentinel-start.sh" ONCALL_TEST_HOUR=06 bash "$supervisor" >/dev/null || fail 'supervisor sentinel'
[[ -f "$tmp/sentinel-live" ]] || fail 'supervisor did not start sentinel outside hours'
echo 'PASS: active, labelled, existing, expired, unknown, dry-run, locks, role lookup, recovery, off-role, heartbeat, wrapped week, overlay and headless publisher'
