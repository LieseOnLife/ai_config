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
mkdir -p "$HOME" "$ONCALL_STATE_DIR" "$tmp/bin"
cat >"$tmp/bin/hc" <<'HC'
#!/usr/bin/env bash
case "$1" in
  ls) if [[ -f "$ONCALL_TEST_ROOT/live" ]]; then echo '{"terminals":[{"address":"t1","state":"live","status":"idle","turn":0}]}'; else echo '{"terminals":[]}'; fi;;
  get) echo '{"address":"t1","state":"live","labels":{"workstreams.role":"orchestrator","workstreams.kind":"oncall"}}';;
  label) printf '%s\n' "$*" >>"$ONCALL_TEST_ROOT/labels";;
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
chmod +x "$tmp/bin/hc" "$tmp/bin/open-tab" "$tmp/bin/workspaces"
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
echo 'PASS: active, labelled, existing, expired, unknown, dry-run, start-lock and stale-lock supervisor cases'
