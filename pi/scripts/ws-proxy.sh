#!/usr/bin/env bash
# ws-proxy.sh - ssh ProxyCommand for Saje's Datadog Workspaces (Herdr machines ws, ws2, ws3).
#
# Usage: ws-proxy.sh <ssh name> <host> <port>   (from ssh_config: ProxyCommand ws-proxy.sh '%n' '%h' '%p')
#        ws-proxy.sh --install                   (writes ~/.ssh/workspaces/01-ws-pool.config)
#
# The workspaces CLI resumes a paused workspace on any ssh connect. Herdr and wmux reconnect in
# the background (ssh -o BatchMode=yes), so they would undo every pause within a minute. While
# agent-supervisor's mark ~/.local/state/ws-pool/paused-<workspace> exists, this refuses those
# background connects. A person's ssh (no BatchMode) still resumes the workspace, as do
# `workspaces resume` and split-agent's launcher; once a minute a refused connect checks whether
# the workspace is running again and, if so, drops the mark and connects.
set -uo pipefail

MARKS="$HOME/.local/state/ws-pool"

if [[ "${1:-}" == --install ]]; then
  conf="$HOME/.ssh/workspaces/01-ws-pool.config"
  # The workspaces CLI wants user files there to start with its own first line.
  cat >"$conf" <<EOF
# Bringing your own custom configuration
# Saje's workspace pool: background ssh (Herdr, wmux) doesn't resume a workspace agent-supervisor
# paused. Written by ~/.pi/agent/scripts/ws-proxy.sh --install (LieseOnLife/ai_config).
Host workspace-saje-liese workspace-saje-liese-*
    ProxyCommand $HOME/.pi/agent/scripts/ws-proxy.sh '%n' '%h' '%p'
EOF
  echo "wrote $conf"; exit 0
fi

(($# == 3)) || { echo "usage: ws-proxy.sh <ssh name> <host> <port> | --install" >&2; exit 2; }
ws=${1#workspace-}
mark="$MARKS/paused-$ws"
if [[ -e "$mark" ]] && ps -o args= -p "$PPID" 2>/dev/null | grep -q 'BatchMode=yes'; then
  if [[ -z "$(find "$mark" -mmin -1 2>/dev/null)" ]]; then
    touch "$mark"
    state=$(workspaces list 2>/dev/null </dev/null | awk -v h="$ws" 'f && $1 == h { print $3; exit } /^NAME/ { f = 1 }')
    [[ "$state" == PROVISIONED ]] && { rm -f "$mark"; exec workspaces resume-if-paused "$@"; }
  fi
  echo "workspace $ws was paused by agent-supervisor; resume it with: workspaces resume $ws" >&2
  exit 1
fi
exec workspaces resume-if-paused "$@"
