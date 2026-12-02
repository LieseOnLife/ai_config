#!/usr/bin/env bash
# agent-supervisor.sh — Get stopped omp agents in Herdr terminals moving again, on this machine.
#
# Usage: agent-supervisor.sh [--dry-run | --install | --uninstall]
#   No flag: one pass. --dry-run: say what a pass would do, without doing it.
#   --install: a pass every 5 minutes (launchd on macOS, cron elsewhere). --uninstall: stop that.
#
# Each pass looks at this machine's Herdr terminals (hc ls) whose label omp.session names a session:
#   - omp died mid-turn (the terminal is back at its shell, the session isn't held by any omp,
#     and its last message is unfinished): run `omp --restore <session>` in that terminal.
#     At most 3 restores per session per day, so a session that keeps crashing isn't looped.
#   - omp is parked (glance starts with 🅿️) for 30+ minutes and `away-check.sh --logins` passes:
#     send one nudge to retry. One nudge per distinct glance line.
#   - omp has been "working" for 2+ hours on one turn: reported in the log, never interrupted.
# Log: ~/.local/state/agent-supervisor/last-run.log (last-ok is touched after a clean pass).

set -uo pipefail

STATE="${AGENT_SUPERVISOR_STATE:-$HOME/.local/state/agent-supervisor}"
LABEL="com.lieseonlife.agent-supervisor"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
script=$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")
here=$(dirname "$script")
dry=false
NUDGE="Supervisor: every login check on this machine passes now (away-check.sh). Retry what you parked. If it's still blocked, stay parked and keep the 🅿️ glance line."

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
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>$HOME/.local/bin:$HOME/.bun/bin:/opt/dogbrew/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>StandardOutPath</key><string>$STATE/last-run.log</string>
  <key>StandardErrorPath</key><string>$STATE/last-run.log</string>
</dict>
</plist>
EOF
      launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
      launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed (launchd, every 5 min)"
    else
      line="*/5 * * * * PATH=$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin /bin/bash $script >>$STATE/last-run.log 2>&1 # $LABEL"
      { crontab -l 2>/dev/null | grep -v "# $LABEL"; echo "$line"; } | crontab - && echo "installed (cron, every 5 min)"
    fi
    exit ;;
  --uninstall)
    if [[ "$(uname)" == Darwin ]]; then launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null; rm -f "$PLIST"
    else crontab -l 2>/dev/null | grep -v "# $LABEL" | crontab -; fi
    echo "uninstalled"; exit ;;
  --dry-run) dry=true ;;
  -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") ;;
  *) echo "error: unknown argument: $1" >&2; exit 2 ;;
esac

mkdir -p "$STATE"
touch "$STATE/restores" "$STATE/nudged" "$STATE/parked-since" "$STATE/working-since"
# The log appends every pass; start over once it passes 1 MB.
[[ -n "$(find "$STATE/last-run.log" -size +1024k 2>/dev/null)" ]] && : >"$STATE/last-run.log"
now=$(date +%s)
status=0
# Run from inside a Herdr terminal, hc send wraps the text in an <hc from="tN"> note, which a
# shell can't parse. The supervisor speaks for nobody's terminal.
unset HC_TERMINAL_ID
say() { echo "  $*"; }
act() { if $dry; then say "would: $*"; else "$@"; fi; }

# Is the session's last message unfinished? (A turn the user stopped on purpose counts as finished.)
unfinished() {
  local last
  last=$(tail -n 400 "$1" | jq -rs '[.[] | select(.type == "message")] | last | .message | "\(.role) \(.stopReason // "")"' 2>/dev/null)
  case "$last" in
    "assistant stop"|"assistant aborted"|"assistant length"|"null "|"") return 1 ;;
    *) return 0 ;;  # user or toolResult last, or the assistant stopped for toolUse or an error
  esac
}

echo "$(date '+%F %T') pass$($dry && echo ' (dry run)')"
if ! terminals=$(hc ls --json 2>/dev/null); then
  say "hc ls failed; is the Herdr server running here?"; exit 1
fi
logins_ok=""   # away-check runs at most once per pass, and only when a parked agent needs it

# The loop reads fd 3, so hc, omp, and away-check can't swallow the terminal list from stdin.
# Fields are split on \x1f: a tab would collapse an empty agent field.
while IFS=$'\x1f' read -r -u 3 addr agent tstatus turn; do
  info=$(hc get "$addr" --json 2>/dev/null) || continue
  session=$(jq -r '.labels["omp.session"] // empty' <<<"$info")
  [[ -n "$session" && -f "$session" ]] || continue
  glance=$(jq -r '.labels["workstreams.glance"] // empty' <<<"$info")
  where=$(jq -r '.labels.where // .where // empty' <<<"$info")
  id=$(basename "$session" .jsonl); id=${id#*_}

  if [[ "$agent" != omp ]]; then
    # omp left this terminal. Restore only a turn it didn't finish, and only if no omp holds it.
    unfinished "$session" || continue
    # Fails closed: no answer from omp means no restore.
    held=$(omp session lease --json -- "$id" 2>/dev/null </dev/null | jq -r '.held | length' 2>/dev/null)
    if [[ "$held" != 0 ]]; then
      [[ -z "$held" ]] && { say "$addr ($where): couldn't ask omp who holds $id; not restoring"; status=1; }
      continue
    fi
    today=$(grep -c "^$id $(date +%F)" "$STATE/restores")
    if (( today >= 3 )); then
      say "$addr ($where): died mid-turn again; 3 restores today already, leaving it for Saje"; status=1; continue
    fi
    say "$addr ($where): omp died mid-turn; restoring $id"
    act hc send "$addr" "omp --restore '$session'" && ! $dry && echo "$id $(date +%F) $now" >>"$STATE/restores"
    continue
  fi

  # omp is running here.
  key="$addr $id"
  if [[ "$tstatus" == working ]]; then
    # A turn number that hasn't moved in 2 hours is worth a look; the supervisor only reports it.
    since=$(awk -v k="$key $turn" '$1" "$2" "$3 == k { print $4; exit }' "$STATE/working-since")
    if [[ -z "$since" ]]; then echo "$key $turn $now" >>"$STATE/working-since"
    elif (( now - since >= 7200 )); then say "$addr ($where): working on turn $turn for $(( (now - since) / 3600 ))h; not touching it"; fi
    continue
  fi
  if [[ "$glance" != 🅿️* ]]; then
    # Not parked (any more): drop its record, so a later park starts its own 30 minutes.
    grep -v "^$key " "$STATE/parked-since" >"$STATE/parked-since.tmp"; mv "$STATE/parked-since.tmp" "$STATE/parked-since"
    continue
  fi
  since=$(awk -v k="$key" '$1" "$2 == k { print $3; exit }' "$STATE/parked-since")
  if [[ -z "$since" ]]; then echo "$key $now" >>"$STATE/parked-since"; continue; fi
  (( now - since >= 1800 )) || continue
  hash=$(printf '%s' "$key $glance" | cksum | cut -d' ' -f1)
  grep -qx "$hash" "$STATE/nudged" && continue
  if [[ -z "$logins_ok" ]]; then
    if "$here/away-check.sh" --logins >"$STATE/away-check.out" 2>&1; then logins_ok=yes; else logins_ok=no; fi
  fi
  if [[ "$logins_ok" == yes ]]; then
    say "$addr ($where): parked 30+ min and logins pass; nudging it to retry"
    act hc send "$addr" "$NUDGE" && ! $dry && echo "$hash" >>"$STATE/nudged"
  fi
done 3< <(jq -r '.terminals[] | select(.state == "live" and (.address | contains("/") | not)) | [.address, (.agent // ""), (if (.status | type) == "object" then .status.state else (.status // "") end), (.turn // 0 | tostring)] | join("\u001f")' <<<"$terminals")

# Forget parked/working records for terminals that moved on, so the files stay small.
for f in parked-since working-since; do
  tail -n 200 "$STATE/$f" >"$STATE/$f.tmp" && mv "$STATE/$f.tmp" "$STATE/$f"
done
tail -n 500 "$STATE/nudged" >"$STATE/nudged.tmp" && mv "$STATE/nudged.tmp" "$STATE/nudged"
awk -v cutoff=$(( now - 7 * 86400 )) '$3 >= cutoff' "$STATE/restores" >"$STATE/restores.tmp" && mv "$STATE/restores.tmp" "$STATE/restores"

(( status == 0 )) && ! $dry && touch "$STATE/last-ok"
exit "$status"
