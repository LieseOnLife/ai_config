#!/usr/bin/env bash
# wake.sh <herdr machine> - make sure a Datadog Workspace that Herdr knows as <machine> (ws, ws2,
# ws3) is running and reachable. Instant when it is; a paused one is resumed (1 to 4 minutes), then
# this waits up to 5 minutes for Herdr to reconnect. Exit 2 with a reason when it can't.
# Exit 3: resumed, but commit signing failed. A resume sets signing up again through the laptop's
# 1Password, which fails while it's locked; `workspaces ssh-config <workspace>` fixes it.
set -uo pipefail

machine=${1:?usage: wake.sh <herdr machine>}
# The workspace name comes from the ssh target set on this laptop (workspace-<name>), not from the
# hostname the machine reports about itself.
mline() { hc machine ls --json </dev/null | jq -r --arg m "$machine" '.machines[] | select(.name == $m) | "\(.target // "") \(.state)"'; }
line=$(mline)
[[ -n "$line" ]] || { echo "no Herdr machine named $machine" >&2; exit 2; }
target=${line%% *}
[[ "${line#* }" == connected ]] && exit 0
host=${target#workspace-}
[[ "$target" == workspace-* && "$host" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "$machine (${target:-no ssh target}) isn't a Datadog Workspace" >&2; exit 2; }
# Drop agent-supervisor's pause mark first, so Herdr's ssh (through ws-proxy.sh) may connect again;
# put it back if the resume fails, so background ssh doesn't resume it later.
mark="$HOME/.local/state/ws-pool/paused-$host" had_mark=false
[[ -e "$mark" ]] && had_mark=true
rm -f "$mark"
command -v workspaces >/dev/null && workspaces resume -- "$host" </dev/null >&2 \
  || { $had_mark && touch "$mark"; echo "$machine is ${line#* } and couldn't be resumed" >&2; exit 2; }
connected=false
for _ in $(seq 60); do
  [[ "$(mline)" == "$target connected" ]] && { connected=true; break; }
  sleep 5
done
$connected || { echo "$machine didn't reconnect within 5 minutes of resuming" >&2; exit 2; }
# A signed commit in a scratch repo there.
hc exec --on "$machine" --timeout 60 sh -c 'd=$(mktemp -d) && cd "$d" && git init -q && git commit -q --allow-empty -S -m probe; s=$?; rm -rf "$d"; exit $s' </dev/null >/dev/null 2>&1 \
  || { echo "$machine resumed, but commit signing fails there: run 'workspaces ssh-config $host' on the laptop with 1Password unlocked" >&2; exit 3; }
