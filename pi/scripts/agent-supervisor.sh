#!/usr/bin/env bash
# agent-supervisor.sh — Get stopped omp agents in Herdr terminals moving again, on this machine.
#
# Usage: agent-supervisor.sh [--dry-run | --install | --uninstall]
#   No flag: one pass. --dry-run: say what a pass would do, without doing it.
#   --install: a pass every 5 minutes (launchd on macOS, cron elsewhere). --uninstall: stop that.
#
# Each pass looks at this machine's Herdr terminals whose label omp.session names a session:
#   - omp died mid-turn, or while its background jobs ran (🔁 glance), and the terminal is back
#     at a bare shell prompt, and no omp holds the session: type `omp --restore <session>` there.
#     At most 3 restores per session per day.
#   - The terminal now runs a different session (Herdr re-ran the pane's command after a restart)
#     while the old one stopped mid-turn: record it as a lost turn; away-check.sh lists it.
#   - omp is parked on a login or signing problem (glance starts `🅿️ parked (login)`) for 30+
#     minutes and `away-check.sh --logins` passes: one nudge to retry, per distinct glance line.
#     Any other park (a decision from Saje, a quota, an outage) is left alone.
#   - omp has been working on one turn for 2+ hours: logged, never interrupted.
# Oncall: restart its orchestrator during a confirmed role window using the shared start guard.
# On the laptop it also manages Saje's Datadog Workspaces (Herdr machines like ws, ws2, ws3):
#   - resumes a paused workspace whose agents were working in the last 24 hours (at most once per
#     12 hours), so its own supervisor can carry on;
#   - pauses a running workspace after 2 hours with nothing to wait for: no agent working (or 🔁
#     waiting on its background jobs), none waiting on Saje (an ask, a ❓/🅿️/[ALERT] glance), no
#     program running in a shell. A resume re-runs every pane's command, so it never pauses one
#     with a pane that started an agent on a prompt, except a split-agent brief (which checks its
#     status file first). It marks the pause in ~/.local/state/ws-pool/ so ws-proxy.sh keeps
#     Herdr's background ssh from resuming it at once. Opt out per workspace:
#     touch $STATE/no-pause-<name>. AGENT_SUPERVISOR_PAUSE_AFTER changes the 2 hours.
# Log: ~/.local/state/agent-supervisor/last-run.log; last-ok is touched after a clean pass.

set -uo pipefail

STATE="${AGENT_SUPERVISOR_STATE:-$HOME/.local/state/agent-supervisor}"
LABEL="com.lieseonlife.agent-supervisor"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
script=$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")
here=$(dirname "$script")
dry=false
NUDGE="Supervisor: every login check on this machine passes now (away-check.sh). Retry what you parked. If it's still blocked, stay parked and keep the 🅿️ glance line."
# Homebrew first: an old omp in ~/.local/bin (the laptop has 18.x there) lacks `session lease`.
TOOLS_PATH="/opt/homebrew/bin:/opt/dogbrew/bin:$HOME/.local/bin:$HOME/.bun/bin:/usr/local/bin:/usr/bin:/bin"

case "${1:-}" in
  --install)
    mkdir -p "$STATE"
    if [[ "$(uname)" == Darwin ]]; then
      mkdir -p "$(dirname "$PLIST")"
      cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$script</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>$TOOLS_PATH</string></dict>
  <key>StandardOutPath</key><string>$STATE/last-run.log</string>
  <key>StandardErrorPath</key><string>$STATE/last-run.log</string>
</dict>
</plist>
EOF
      launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
      launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed (launchd, every 5 min)"
    else
      # A login shell, so cron gets the same PATH, VAULT_ADDR and SSH_AUTH_SOCK as an ssh session.
      line="*/5 * * * * zsh -lc '/bin/bash $script' >>$STATE/last-run.log 2>&1 # $LABEL"
      command -v zsh >/dev/null || line="*/5 * * * * bash -lc '/bin/bash $script' >>$STATE/last-run.log 2>&1 # $LABEL"
      { crontab -l 2>/dev/null | grep -v "# $LABEL"; echo "$line"; } | crontab - && echo "installed (cron, every 5 min)"
    fi
    exit ;;
  --uninstall)
    if [[ "$(uname)" == Darwin ]]; then launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null; rm -f "$PLIST"
    else crontab -l 2>/dev/null | grep -v "# $LABEL" | crontab -; fi
    echo "uninstalled"; exit ;;
  --dry-run) dry=true ;;
  -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") ;;
  *) echo "error: unknown argument: $1" >&2; exit 2 ;;
esac

mkdir -p "$STATE"
# One pass at a time. A lock whose owner died is taken over.
if ! mkdir "$STATE/lock" 2>/dev/null; then
  owner=$(cat "$STATE/lock/pid" 2>/dev/null)
  if [[ -n "$owner" ]] && kill -0 "$owner" 2>/dev/null; then echo "$(date '+%F %T') another pass is running"; exit 0; fi
  rm -rf "$STATE/lock"; mkdir "$STATE/lock" 2>/dev/null || exit 0
fi
echo $$ >"$STATE/lock/pid"
trap 'rm -rf "$STATE/lock"' EXIT
for f in restores nudged parked-since working-since sessions lost ws-working ws-resumed ws-busy; do touch "$STATE/$f"; done
# The log appends every pass; start over once it passes 1 MB.
[[ -n "$(find "$STATE/last-run.log" -size +1024k 2>/dev/null)" ]] && : >"$STATE/last-run.log"
export PATH="$PATH:$TOOLS_PATH"   # the caller's tools win; these fill gaps (cron, launchd)
# Run from inside a Herdr terminal, hc send wraps the text in an <hc from="tN"> note, which a
# shell can't parse. The supervisor speaks for nobody's terminal.
unset HC_TERMINAL_ID
now=$(date +%s)
status=0
say() { echo "  $*"; }
act() { if $dry; then say "would: $*"; else "$@" >/dev/null; fi; }
save() { cat >"$1.$$" && mv "$1.$$" "$1"; }          # replace a state file in one step
drop() { awk -v p="$2" 'index($0, p) != 1' "$STATE/$1" | save "$STATE/$1"; }  # drop lines starting with $2
squote() { local sq="'" rep="'\\''"; printf "'%s'" "${1//$sq/$rep}"; }

# How did the session end? "exited": omp quit normally. "unfinished": a turn cut off mid-flight
# (the last message is a user prompt, a tool result, or a tool call, and no question to Saje is
# open). "finished": anything else, including errors, aborts, and clean stops.
turn_state() {
  tail -n 400 "$1" | jq -rs '
    . as $e
    | ([range(0; length) | select($e[.].type == "message")] | last) as $i
    | if any($e[]; .type == "custom" and .customType == "session_exit" and .data.kind == "normal"
             and ($i == null or (.timestamp // "") >= ($e[$i].timestamp // ""))) then "exited"
      elif $i == null then "finished"
      elif ([$e[$i + 1:][] | select(.type == "custom" and .customType == "tool_execution_start")] | last | .data.toolName) == "ask" then "finished"
      else ($e[$i].message | "\(.role) \(.stopReason // "")")
           | if . == "user " or . == "toolResult " or . == "assistant toolUse" then "unfinished" else "finished" end
      end' 2>/dev/null
}
# Does any omp hold the session? Returns 0 held, 1 free, 2 can't tell (callers treat it as held).
held() {
  local n
  n=$(omp session lease --json -- "$1" 2>/dev/null </dev/null | jq -r '(.held + .unknown) | length' 2>/dev/null)
  [[ "$n" == 0 ]] && return 1
  [[ -n "$n" ]] && return 0
  return 2
}
# Is this terminal at a bare shell prompt (the shell itself in the foreground)?
at_shell() {
  jq -e '.pid != null and .foreground.pid == .pid and (.foreground.name | test("^-?(zsh|bash|fish|sh|dash|ksh)$"))' <<<"$1" >/dev/null
}
# Is omp in the foreground and not mid-turn?
omp_idle() {
  jq -e '.foreground.name == "omp" and ((.status.state // "") != "working")' <<<"$1" >/dev/null
}

echo "$(date '+%F %T') pass$($dry && echo ' (dry run)')"
if ! terminals=$(hc ls --json 2>/dev/null </dev/null); then
  say "hc ls failed; is the Herdr server running here?"; exit 1
fi
# Refresh missing or ending role windows daily from 07:00 to 22:00, at most once per two hours.
oncall_state=${ONCALL_STATE_DIR:-$HOME/.local/state/oncall}
oncall_check=${AGENT_SUPERVISOR_ONCALL_CHECK:-$HOME/.pi/agent/skills/oncall-orchestrator/scripts/role-check.sh}
oncall_refresh=${AGENT_SUPERVISOR_ONCALL_REFRESH:-$HOME/.pi/agent/skills/oncall-orchestrator/scripts/role-refresh.sh}
file_mtime() { stat -f '%m' "$1" 2>/dev/null || stat -c '%Y' "$1" 2>/dev/null; }
if [[ $(uname) == Darwin && -x "$oncall_check" ]]; then
  hour=$((10#$(date +%H)))
  last_check=0; [[ ! -f "$STATE/oncall-role-check" ]] || read -r last_check <"$STATE/oncall-role-check"
  end_day=$(date -j -v+1d -v0H -v0M -v0S +%s 2>/dev/null || date -d 'tomorrow 00:00' +%s)
  needs_check=false
  # Primary changes on its own schedule, so an ended Primary entry (confirmed or not) is refreshed too.
  if [[ ! -f "$oncall_state/window.json" ]] || jq -e --argjson end "$end_day" --argjson now "$now" '(.roles.primary == null) or ((.roles.primary.end // 0) <= $now) or any(.roles[]; .confirmed == true and (.end | type == "number") and .end < $end)' "$oncall_state/window.json" >/dev/null; then needs_check=true; fi
  if $needs_check && (( hour >= 7 && hour < 22 && now - last_check >= 7200 )); then
    if $dry; then say 'would refresh Oncall roles'
    else
      if "$oncall_refresh" "$oncall_check"; then say 'Oncall roles refreshed'
      else say 'Oncall role lookup failed; retaining prior windows'; status=1; fi
    fi
  fi
fi
oncall_start=${AGENT_SUPERVISOR_ONCALL_START:-$HOME/.pi/agent/skills/oncall-orchestrator/scripts/start.sh}
# Nudge only a live omp terminal while a role is active: once it wraps, its watcher is meant to be
# stopped. A missing heartbeat gets a 15-minute startup grace period.
if [[ $(uname) == Darwin && -x "$oncall_start" ]] && "$oncall_start" --active; then
  days=$(( $(date +%u) - 1 ))
  week=$(date -v-"${days}"d +%F 2>/dev/null || date -d "$days days ago" +%F)
  heartbeat=$oncall_state/$week/heartbeat
  while IFS= read -r oncall_addr; do
    [[ -n "$oncall_addr" ]] || continue
    info=$(hc get "$oncall_addr" --json 2>/dev/null </dev/null) || continue
    jq -e '.state == "live" and .labels["workstreams.kind"] == "oncall"' <<<"$info" >/dev/null || continue
    omp_idle "$info" || continue
    first_file=$STATE/oncall-first-${oncall_addr//\//_}
    first=$now; [[ ! -f "$first_file" ]] || read -r first <"$first_file"
    if [[ ! -f "$first_file" ]] && ! $dry; then printf '%s\n' "$now" >"$first_file"; fi
    beat=$first; [[ ! -f "$heartbeat" ]] || beat=$(file_mtime "$heartbeat")
    nudge_file=$STATE/oncall-nudge-${oncall_addr//\//_}
    last_nudge=0; [[ ! -f "$nudge_file" ]] || read -r last_nudge <"$nudge_file"
    if (( now - beat > 900 && now - last_nudge >= 3600 )); then
      if $dry; then say "would nudge Oncall watcher: $oncall_addr"
      elif hc send -- "$oncall_addr" 'Supervisor: the Oncall watcher heartbeat is stale. Restart your watcher job.' </dev/null >/dev/null; then
        printf '%s\n' "$now" >"$nudge_file"; say "nudged stale Oncall watcher: $oncall_addr"
      else say "could not nudge Oncall watcher: $oncall_addr"; status=1
      fi
    fi
  done < <(jq -r '.terminals[] | select(.state == "live") | .address' <<<"$terminals")
fi
# Keep the model-free role watcher present on the laptop, including weekends and off weeks.
sentinel_start=${AGENT_SUPERVISOR_SENTINEL_START:-$HOME/.pi/agent/skills/oncall-orchestrator/scripts/sentinel-start.sh}
if [[ $(uname) == Darwin && -x "$sentinel_start" ]]; then
  if $dry; then "$sentinel_start" --dry-run || status=1
  else "$sentinel_start" || status=1
  fi
fi
# The same guarded launcher is used by /morning. It ignores missing or expired windows.
if [[ -x "$oncall_start" ]]; then
  if $dry; then "$oncall_start" --dry-run || status=1
  else "$oncall_start" || status=1
  fi
fi
logins_ok=""   # away-check runs at most once per pass, and only when a parked agent needs it

# The loop reads fd 3, so hc, omp, and away-check can't swallow the terminal list from stdin.
# Fields are split on \x1f: a tab would collapse an empty field.
while IFS=$'\x1f' read -r -u 3 addr tstatus turn; do
  info=$(hc get "$addr" --json 2>/dev/null </dev/null) || continue
  session=$(jq -r '.labels["omp.session"] // empty' <<<"$info")
  [[ -n "$session" && -f "$session" ]] || continue
  glance=$(jq -r '.labels["workstreams.glance"] // empty' <<<"$info")
  where=$(jq -r '.labels.where // .where // empty' <<<"$info")
  id=$(basename "$session" .jsonl); id=${id#*_}

  # Herdr re-ran this pane's command after a restart: the session it had before may have been cut off.
  before=$(awk -v a="$addr" 'index($0, a " ") == 1 { print substr($0, length(a) + 2); exit }' "$STATE/sessions")
  if [[ -n "$before" && "$before" != "$session" && -f "$before" ]] && ! grep -qF -- "$before" "$STATE/lost" \
     && [[ "$(turn_state "$before")" == unfinished ]]; then
    held "$(basename "$before" .jsonl | sed 's/^[^_]*_//')"; before_lease=$?
  else
    before_lease=0
  fi
  if (( before_lease == 1 )); then
    say "$addr ($where): a restart replaced a session that stopped mid-turn: $before"
    $dry || printf '%s\t%s\t%s\n' "$before" "$where" "$now" >>"$STATE/lost"
  fi
  $dry || { drop sessions "$addr "; echo "$addr $session" >>"$STATE/sessions"; }
  seen_addrs="${seen_addrs:-} $addr "

  if at_shell "$info"; then
    # Oncall orchestrators and the role sentinel are restarted only by their own role-window launchers.
    if jq -e '.labels["workstreams.kind"] == "oncall" or .labels["workstreams.role"] == "sentinel"' <<<"$info" >/dev/null 2>&1; then continue; fi
    # omp left this terminal and it's back at the prompt.
    # Restore a turn cut off mid-flight, or a 🔁 agent that died while its background jobs ran.
    state=$(turn_state "$session")
    [[ "$state" == unfinished || ( "$state" == finished && "$glance" == 🔁* ) ]] || continue
    held "$id"; lease=$?
    if (( lease == 2 )); then
      say "$addr ($where): couldn't ask $(command -v omp) who holds $id; not restoring"; status=1; continue
    fi
    (( lease == 1 )) || continue
    today=$(grep -c "^$id $(date +%F)" "$STATE/restores")
    if (( today >= 3 )); then
      say "$addr ($where): stopped mid-turn again; 3 restores today already, leaving it for Saje"; status=1; continue
    fi
    say "$addr ($where): omp stopped mid-turn; restoring $id"
    act hc send -- "$addr" "omp --restore $(squote "$session")" && ! $dry && echo "$id $(date +%F) $now" >>"$STATE/restores"
    continue
  fi

  [[ "$(jq -r '.foreground.name // empty' <<<"$info")" == omp ]] || continue  # something else is running
  key="$addr $id"
  if [[ "$tstatus" == working ]]; then
    # A turn number that hasn't moved in 2 hours is worth a look; the supervisor only reports it.
    since=$(awk -v k="$key $turn" '$1" "$2" "$3 == k { print $4; exit }' "$STATE/working-since")
    if [[ -z "$since" ]]; then $dry || echo "$key $turn $now" >>"$STATE/working-since"
    elif (( now - since >= 7200 )); then say "$addr ($where): working on turn $turn for $(( (now - since) / 3600 ))h; not touching it"; fi
    continue
  fi
  if [[ "$glance" != 🅿️* ]]; then
    $dry || drop parked-since "$key "   # not parked (any more): a later park starts its own 30 minutes
    continue
  fi
  since=$(awk -v k="$key" '$1" "$2 == k { print $3; exit }' "$STATE/parked-since")
  if [[ -z "$since" ]]; then $dry || echo "$key $now" >>"$STATE/parked-since"; continue; fi
  (( now - since >= 1800 )) || continue
  # Only a login block can be fixed by logins passing; agents mark one `🅿️ parked (login)`.
  [[ "$glance" == "🅿️ parked (login)"* ]] || continue
  hash=$(printf '%s' "$key $glance" | cksum | cut -d' ' -f1)
  grep -qx "$hash" "$STATE/nudged" && continue
  if [[ -z "$logins_ok" ]]; then
    if "$here/away-check.sh" --logins >"$STATE/away-check.out" 2>&1 </dev/null; then logins_ok=yes; else logins_ok=no; fi
  fi
  [[ "$logins_ok" == yes ]] || continue
  # The login check takes a while; make sure Saje didn't start a turn, switch sessions, or unpark.
  info=$(hc get "$addr" --json 2>/dev/null </dev/null) || continue
  omp_idle "$info" || continue
  [[ "$(jq -r '.labels["omp.session"] // empty' <<<"$info")" == "$session" \
     && "$(jq -r '.labels["workstreams.glance"] // empty' <<<"$info")" == "$glance" ]] || continue
  say "$addr ($where): parked 30+ min and logins pass; nudging it to retry"
  act hc send -- "$addr" "$NUDGE" && ! $dry && echo "$hash" >>"$STATE/nudged"
done 3< <(jq -r '.terminals[] | select(.state == "live" and (.address | contains("/") | not))
                 | [.address, (if (.status | type) == "object" then .status.state else (.status // "") end), (.turn // 0 | tostring)]
                 | join("\u001f")' <<<"$terminals")

# Lost turns stay listed until their session is restored (held again) or finishes, or for 48 hours.
# shellcheck disable=SC2034 # The middle field preserves the TSV column positions.
while IFS=$'\t' read -r -u 4 lost_session lost_where lost_at; do
  lost_id=$(basename "$lost_session" .jsonl); lost_id=${lost_id#*_}
  if [[ ! -f "$lost_session" || "$(turn_state "$lost_session")" != unfinished ]] || (( now - ${lost_at:-0} > 172800 )) || held "$lost_id"; then
    $dry || drop lost "$lost_session"
  fi
done 4<"$STATE/lost"
# Forget terminals that are gone, so a reused address can't look like a restart.
$dry || awk -v keep="${seen_addrs:-}" 'index(keep, " " $1 " ") > 0' "$STATE/sessions" | save "$STATE/sessions"

# Laptop only: resume a paused workspace whose agents were working in the 24 hours before it
# went quiet, once per stretch of work, and pause one that has had nothing to do for a while.
# Opt out per workspace: touch $STATE/no-resume-<name> or $STATE/no-pause-<name>.
if [[ "$(uname)" == Darwin ]] && command -v workspaces >/dev/null; then
  # Workspace names come from the ssh targets set on this laptop (workspace-<name>), not from the
  # hostname a machine reports about itself; other Herdr machines aren't ours to pause.
  machines=$(hc machine ls --json 2>/dev/null </dev/null | jq -r '.machines[]
    | select((.target // "") | test("^workspace-[a-z0-9][a-z0-9-]*$")) | "\(.name) \(.target | ltrimstr("workspace-")) \(.state)"')
  pause_after=${AGENT_SUPERVISOR_PAUSE_AFTER:-7200}
  WS_MARKS="$HOME/.local/state/ws-pool"; mkdir -p "$WS_MARKS" && chmod 700 "$WS_MARKS"
  workspaces list >"$STATE/workspaces.out" 2>&1 </dev/null; listed=$?
  ws_state() { awk -v h="$1" 'f && NF >= 4 && $1 == h { print $3; exit } /^NAME/ { f = 1 }' "$STATE/workspaces.out"; }
  # Rules over hc get terminals. active: working, or a 🔁 glance (its turn ended while background
  # jobs or subagents run). busy: active, or waiting on Saje (the needs-you rule matches the
  # sidebar's), or a program other than a shell in a terminal no agent reports on.
  # shellcheck disable=SC2016 # Variables belong to jq, not the shell.
  WS_JQ='def st: if (.status | type) == "object" then .status.state else (.status // "") end;
    def glance: .labels["workstreams.glance"] // "" | sub("^\\s+"; "");
    def active: st == "working" or (glance | startswith("🔁"));
    def busy: st as $s | glance as $g | (.foreground.name // "") as $f
      | active or $s == "blocked" or ($g | test("^(❓|🅿|🚨|❗)|needs you(:\\s*[1-9]| now)"; "i"))
      or ($s == "" and $f != "" and ($f | test("^-?(zsh|bash|fish|sh|dash|ksh)$") | not));
    def agentcli: split("/") | last | IN("omp", "pi", "claude", "codex");
    def reruns_prompt: (.argv // []) as $a | ([$a | to_entries[] | select(.value | agentcli) | .key] | first) as $i
      | $i != null and any($a[$i + 1:][]; (startswith("-") | not)
        and (test("^Read \\S*/\\.local/state/split/[A-Za-z0-9._-]+\\.md and follow it\\.$") | not));'
  while read -r -u 5 machine host mstate; do
    [[ -n "$host" ]] || continue
    # Not reachable (paused, or a dropped link): when it's back, its quiet clock starts over.
    if [[ "$mstate" != connected ]]; then $dry || drop ws-busy "$host "; continue; fi
    # hc ls has no labels, foreground or argv; hc get has them, one terminal at a time.
    addrs=$(jq -r --arg m "$machine/" '.terminals[] | select(.state == "live" and (.address | startswith($m))) | .address' <<<"$terminals")
    details=$(while read -r a; do [[ -z "$a" ]] || hc get "$a" --json </dev/null 2>/dev/null; done <<<"$addrs" | jq -s .)
    # hc get missed a terminal: count it busy and keep the records as they are.
    if [[ "$(jq length <<<"$details")" != "$(grep -c . <<<"$addrs")" ]]; then
      $dry || { drop ws-busy "$host "; echo "$host $now" >>"$STATE/ws-busy"; }
      continue
    fi
    # Remember whether its agents are working right now (idle clears the record).
    $dry || drop ws-working "$host "
    if jq -e "$WS_JQ"' any(.[]; active)' <<<"$details" >/dev/null; then
      $dry || echo "$host $now" >>"$STATE/ws-working"
    fi
    # Busy: something there still needs time or an answer.
    if jq -e "$WS_JQ"' any(.[]; busy)' <<<"$details" >/dev/null; then
      $dry || { drop ws-busy "$host "; echo "$host $now" >>"$STATE/ws-busy"; }
      continue
    fi
    busy=$(awk -v h="$host" '$1 == h { print $2; exit }' "$STATE/ws-busy")
    # First sight: start its quiet clock now, so a new workspace gets the full window.
    [[ -n "$busy" ]] || { $dry || echo "$host $now" >>"$STATE/ws-busy"; continue; }
    (( now - busy >= pause_after )) && [[ ! -e "$STATE/no-pause-$host" ]] || continue
    # Only a running Datadog Workspace: other Herdr machines aren't ours to pause.
    (( listed == 0 )) && [[ "$(ws_state "$host")" == PROVISIONED ]] || continue
    # Resume re-runs every pane's command. A pane that started an agent with a prompt would get
    # that prompt again, unless it's a split-agent brief, which checks its status file first.
    unsafe=$(jq -r "$WS_JQ"' [.[] | select(reruns_prompt) | .address] | join(" ")' <<<"$details")
    if [[ -n "$unsafe" ]]; then
      say "workspace $host ($machine): idle, but not pausing: $unsafe would re-run its first prompt on resume (close it to allow a pause)"
      continue
    fi
    say "workspace $host ($machine): nothing to wait for since $(date -r "$busy" '+%H:%M'); pausing it (opt out: touch $STATE/no-pause-$host)"
    # The mark keeps Herdr's and wmux's background ssh from resuming it (ws-proxy.sh).
    $dry || touch "$WS_MARKS/paused-$host"
    if act workspaces pause -- "$host"; then
      # Idle now, so drop its working record too: the resume below is for workspaces paused mid-work.
      $dry || { touch "$WS_MARKS/paused-$host"; drop ws-busy "$host "; drop ws-working "$host "; }
    else
      rm -f "$WS_MARKS/paused-$host"
    fi
  done 5< <(printf '%s\n' "$machines")
  if (( listed == 0 )); then
    while read -r -u 6 host wstate; do
      [[ "$wstate" == PAUSED && ! -e "$STATE/no-resume-$host" ]] || continue
      worked=$(awk -v h="$host" '$1 == h { print $2; exit }' "$STATE/ws-working")
      resumed=$(awk -v h="$host" '$1 == h { print $2; exit }' "$STATE/ws-resumed")
      [[ -n "$worked" ]] || continue
      (( now - worked < 86400 )) || continue
      # Once per stretch of work: not again until its agents are seen working after this resume.
      [[ -z "$resumed" ]] || (( resumed < worked && now - resumed >= 43200 )) || continue
      say "workspace $host: paused while its agents were working; resuming it (opt out: touch $STATE/no-resume-$host)"
      $dry || rm -f "$WS_MARKS/paused-$host"
      act workspaces resume -- "$host" && ! $dry && { drop ws-resumed "$host "; echo "$host $now" >>"$STATE/ws-resumed"; }
    done 6< <(awk 'f && NF >= 4 { print $1, $3 } /^NAME/ { f = 1 }' "$STATE/workspaces.out")
  else
    say "workspaces list failed: $(head -1 "$STATE/workspaces.out")"; status=1
  fi
fi

# Keep the state files small.
for f in parked-since working-since sessions; do tail -n 300 "$STATE/$f" | save "$STATE/$f"; done
tail -n 500 "$STATE/nudged" | save "$STATE/nudged"
awk -v cutoff=$(( now - 7 * 86400 )) '$3 >= cutoff' "$STATE/restores" | save "$STATE/restores"

(( status == 0 )) && ! $dry && touch "$STATE/last-ok"
exit "$status"
