#!/usr/bin/env bash
# wake.sh <herdr machine> - make sure a Datadog Workspace that Herdr knows as <machine> (ws, ws2,
# ws3) is running and reachable. Instant when it is; a paused one is resumed (1 to 4 minutes), then
# this waits up to 5 minutes for Herdr to reconnect. Exit 2 with a reason when it can't.
# Exit 3: resumed, but commit signing failed. A resume sets signing up again through the laptop's
# 1Password, which fails while it's locked; `workspaces ssh-config <workspace>` fixes it.
set -uo pipefail

machine=${1:?usage: wake.sh <herdr machine>}
mline() { hc machine ls --json </dev/null | jq -r --arg m "$machine" '.machines[] | select(.name == $m) | "\(.host) \(.state)"'; }
line=$(mline)
[[ -n "$line" ]] || { echo "no Herdr machine named $machine" >&2; exit 2; }
host=${line%% *}
[[ "${line#* }" == connected ]] && exit 0
# Drop agent-supervisor's pause mark first, so Herdr's ssh (through ws-proxy.sh) may connect again.
rm -f "$HOME/.local/state/ws-pool/paused-$host"
command -v workspaces >/dev/null && workspaces resume "$host" </dev/null >&2 \
  || { echo "$machine is ${line#* } and couldn't be resumed" >&2; exit 2; }
connected=false
for _ in $(seq 60); do
  [[ "$(mline)" == "$host connected" ]] && { connected=true; break; }
  sleep 5
done
$connected || { echo "$machine didn't reconnect within 5 minutes of resuming" >&2; exit 2; }
# A signed commit in a scratch repo there.
hc exec --on "$machine" --timeout 60 sh -c 'd=$(mktemp -d) && cd "$d" && git init -q && git commit -q --allow-empty -S -m probe; s=$?; rm -rf "$d"; exit $s' </dev/null >/dev/null 2>&1 \
  || { echo "$machine resumed, but commit signing fails there: run 'workspaces ssh-config $host' on the laptop with 1Password unlocked" >&2; exit 3; }
