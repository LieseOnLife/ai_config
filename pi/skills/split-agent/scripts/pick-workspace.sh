#!/usr/bin/env bash
# pick-workspace.sh - choose the Datadog Workspace (Herdr machine) for the next agent and reserve a
# slot on it. The one allocator for swarm slices, split-agent handoffs and remote subagents.
#
# Usage: pick-workspace.sh --reserve <id> [--machines ws,ws2,ws3] [--cap 4] [--ttl 600]
#        pick-workspace.sh --release <id>
#
# Prints the machine name. Picks, among --machines (default: every Herdr machine named ws, ws2, ...):
# the fewest agents (live agent terminals, including ones still booting, plus unexpired
# reservations), then the lowest 1-minute load, then list order. A machine at --cap is skipped.
# Paused machines are woken (wake.sh) only when no running one has room.
# Exit 2: no machine reachable. Exit 3: the only machines with room failed commit signing on
# resume (the fix is printed). Exit 4: every reachable machine is at the cap.
# A reservation holds the slot until the agent's terminal is live (release it then) or --ttl
# seconds pass.
set -uo pipefail

dir=$(dirname -- "$0")
state="$HOME/.local/state/ws-pool"
reservations="$state/reserve"
lock="$state/alloc.lock"
machines="" cap=4 ttl=600 id="" release=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --machines) machines="$2" ;;
    --cap) cap="$2" ;;
    --ttl) ttl="$2" ;;
    --reserve) id="$2" ;;
    --release) release="$2" ;;
    *) echo "unknown argument: $1" >&2; exit 64 ;;
  esac
  shift 2
done

held=false
# The lock covers counting, reserving and releasing, which take seconds; a wake (minutes) runs outside it.
acquire() {
  # A lock left by a killed run would block every allocation.
  find "$lock" -maxdepth 0 -mmin +2 -exec rmdir {} \; 2>/dev/null
  for _ in $(seq 60); do mkdir "$lock" 2>/dev/null && { held=true; return 0; }; sleep 0.5; done
  echo "allocator lock busy: $lock" >&2; exit 2
}
release_lock() { $held && rmdir "$lock" 2>/dev/null; held=false; }
trap release_lock EXIT

if [[ -n "$release" ]]; then
  [[ "$release" =~ ^[A-Za-z0-9._-]+$ && "$release" != .* ]] || { echo "bad --release id: $release" >&2; exit 64; }
  mkdir -p "$state" && chmod 700 "$state"
  acquire
  rm -f "$reservations"/*/"$release" || { echo "couldn't release $release" >&2; exit 2; }
  exit 0
fi
[[ -n "$id" && "$id" =~ ^[A-Za-z0-9._-]+$ && "$id" != .* ]] || { echo "usage: pick-workspace.sh --reserve <id> [--machines ...] [--cap N]" >&2; exit 64; }
[[ "$cap" =~ ^[0-9]+$ && "$ttl" =~ ^[0-9]+$ ]] || { echo "--cap and --ttl take whole numbers" >&2; exit 64; }
mkdir -p "$state" && chmod 700 "$state"

refresh() {
  mls=$(hc machine ls --json </dev/null) || { echo "hc machine ls failed" >&2; exit 2; }
  # Without the terminal list every machine would look empty and could go over the cap.
  terminals=$(hc ls --json </dev/null) || { echo "hc ls failed" >&2; exit 2; }
  jq -e '.terminals | type == "array"' <<<"$terminals" >/dev/null || { echo "hc ls gave no terminal list" >&2; exit 2; }
}
state_of() { jq -r --arg m "$1" '.machines[] | select(.name == $m) | .state' <<<"$mls"; }
# Live agent terminals: ones reporting a status, an agent CLI still booting, and remote-task runs
# (named rt-…), which show as bash until omp reports.
agents_on() {
  jq --arg m "$1/" '[.terminals[] | select(.state == "live" and (.address | startswith($m))
    and (.status != null or ((.agent // "") | test("^(omp|pi|claude|codex)$")) or ((.name // "") | startswith("rt-"))))] | length' <<<"$terminals"
}
reserved_on() {
  local d="$reservations/$1"
  [[ -d "$d" ]] || { echo 0; return; }
  find "$d" -type f -mmin "-$(( (ttl + 59) / 60 ))" | wc -l | tr -d ' '
}
load_of() { hc exec --on "$1" --timeout 15 cat /proc/loadavg </dev/null 2>/dev/null | cut -d' ' -f1; }

# Sets best to the connected candidate with room, or empty; full=true when one was at the cap.
# Machines whose resume broke commit signing ($unsigned) are skipped until Saje fixes them.
unsigned=","
pick_connected() {
  local m count load best_count="" best_load=""
  best="" full=false
  for m in "${candidates[@]}"; do
    [[ "$(state_of "$m")" == connected && "$unsigned" != *",$m,"* ]] || continue
    count=$(( $(agents_on "$m") + $(reserved_on "$m") ))
    (( count < cap )) || { full=true; continue; }
    load=$(load_of "$m"); load=${load:-99}
    if [[ -z "$best" ]] || (( count < best_count )) ||
       { (( count == best_count )) && awk -v a="$load" -v b="$best_load" 'BEGIN { exit !(a < b) }'; }; then
      best="$m" best_count="$count" best_load="$load"
    fi
  done
}

reserve() {
  if ! { mkdir -p "$reservations/$1" && : >"$reservations/$1/$id"; }; then echo "couldn't record the reservation on $1" >&2; exit 2; fi
  echo "$1"; exit 0
}

refresh
if [[ -z "$machines" ]]; then
  machines=$(jq -r '[.machines[].name | select(test("^ws[0-9]*$"))] | join(",")' <<<"$mls")
fi
[[ -n "$machines" ]] || { echo "no workspace machines in Herdr" >&2; exit 2; }
IFS=, read -r -a candidates <<<"$machines"

acquire
refresh
pick_connected
[[ -n "$best" ]] && reserve "$best"
release_lock

# No running workspace has room: wake paused ones, one at a time, until one does.
signing_fix=""
for m in "${candidates[@]}"; do
  [[ "$(state_of "$m")" == connected ]] && continue
  out=$("$dir/wake.sh" "$m" 2>&1); rc=$?
  if (( rc == 3 )); then signing_fix+="$m: $out"$'\n'; unsigned+="$m,"; continue; fi
  (( rc == 0 )) || continue
  acquire
  refresh
  pick_connected
  [[ -n "$best" ]] && reserve "$best"
  release_lock
done

[[ -n "$signing_fix" ]] && { printf '%s' "$signing_fix" >&2; exit 3; }
$full && { echo "every reachable workspace has $cap agents" >&2; exit 4; }
echo "no workspace reachable among $machines" >&2
exit 2
