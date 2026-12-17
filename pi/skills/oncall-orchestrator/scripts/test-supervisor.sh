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
cat >"$tmp/bin/hc" <<'HC'
#!/usr/bin/env bash
case "$1" in
  ls) if [[ ${ONCALL_TEST_PROJECT_LIVE:-0} == 1 && $* == *'workstreams.project=Oncall'* ]]; then echo '{"terminals":[{"address":"project1","state":"live"}]}'; elif [[ -f "$ONCALL_TEST_ROOT/live" ]]; then echo '{"terminals":[{"address":"t1","state":"live","status":"idle","turn":0}]}'; else echo '{"terminals":[]}'; fi;;
  get) printf '{"address":"t1","state":"live","status":{"state":"%s"},"foreground":{"name":"omp"},"labels":{"workstreams.role":"orchestrator","workstreams.kind":"oncall"}}\n' "${ONCALL_TEST_STATUS:-idle}";;
  label) printf '%s\n' "$*" >>"$ONCALL_TEST_ROOT/labels";;
  send) [[ "$2" == -- ]] || exit 2; printf '%s\n' "$4" >>"$ONCALL_TEST_ROOT/nudges";;
  *) exit 1;;
esac
HC
cat >"$tmp/bin/open-tab" <<'LAUNCH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$ONCALL_TEST_ROOT/launches"
touch "$ONCALL_TEST_ROOT/live"
echo 'host=herdr target=t1'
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
DATE
export BASH_ENV="$tmp/clock"
chmod +x "$tmp/bin/hc" "$tmp/bin/open-tab" "$tmp/bin/workspaces" "$tmp/bin/role-check"
fail() { echo "FAIL: $*" >&2; exit 1; }
now=$(date +%s)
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
mkdir "$ONCALL_STATE_DIR/.start.lock"
bash "$supervisor" >/dev/null || fail 'start guard'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 1 ]] || fail 'lock permitted duplicate'
touch -t "$(date -r "$((now - 1200))" +%Y%m%d%H%M.%S)" "$ONCALL_STATE_DIR/.start.lock"
bash "$supervisor" >/dev/null || fail 'stale guard'
[[ $(wc -l <"$tmp/launches" | tr -d ' ') == 2 && ! -e "$ONCALL_STATE_DIR/.start.lock" ]] || fail 'stale lock blocked the start'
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
bash "$supervisor" >/dev/null || fail 'heartbeat nudge'
bash "$supervisor" >/dev/null || fail 'heartbeat rate limit'
[[ -f "$tmp/nudges" && $(wc -l <"$tmp/nudges" | tr -d ' ') == 1 ]] || fail 'stale watcher nudge not rate-limited'
# A wrapped role stays stopped, but a new window or another role can start in the same week.
rm "$tmp/live"
jq -nc --argjson at "$now" '{at:$at,roles:["ih"]}' >"$ONCALL_STATE_DIR/$week/wrapped"
bash "$here/start.sh" >/dev/null || fail 'wrapped role'
[[ ! -f "$tmp/live" ]] || fail 'wrapped role restarted'
jq -nc --argjson start "$((now - 10))" --argjson end "$((now + 600))" '{roles:{primary:{confirmed:true,start:$start,end:$end}}}' >"$ONCALL_STATE_DIR/window.json"
bash "$here/start.sh" >/dev/null || fail 'different role after wrap'
[[ -f "$tmp/live" ]] || fail 'different role suppressed by wrap'
rm "$tmp/live"
jq -nc --argjson at "$((now - 20))" '{at:$at,roles:["primary"]}' >"$ONCALL_STATE_DIR/$week/wrapped"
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
jq -nc --argjson at "$((now - 10))" '{at:$at,roles:["ih"]}' >"$tmp/morning/$week/wrapped"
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
echo 'PASS: active, labelled, existing, expired, unknown, dry-run, locks, role lookup, recovery, off-role, heartbeat, wrapped week, overlay and headless publisher'
