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
# `workspaces resume` and split-agent's wake.sh; once a minute a refused connect checks whether
# the workspace is running again and, if so, drops the mark and connects.
set -uo pipefail

MARKS="$HOME/.local/state/ws-pool"

if [[ "${1:-}" == --install ]]; then
  dir="$HOME/.ssh/workspaces" conf="$HOME/.ssh/workspaces/01-ws-pool.config"
  # The directory belongs to the workspaces CLI; only a missing ~/.ssh gets made here, private.
  { [[ -d "$HOME/.ssh" ]] || mkdir -m 700 "$HOME/.ssh"; } && mkdir -p "$dir" || exit 1
  # Single-quoted for the shell ssh runs ProxyCommand with.
  q="'" script="$HOME/.pi/agent/scripts/ws-proxy.sh"
  tmp=$(umask 077 && mktemp "$dir/.01-ws-pool.XXXXXX") || exit 1
  # The workspaces CLI wants user files there to start with its own first line.
  if cat >"$tmp" <<EOF && mv -f "$tmp" "$conf"; then
# Bringing your own custom configuration
# Saje's workspace pool: background ssh (Herdr, wmux) doesn't resume a workspace agent-supervisor
# paused. Written by ~/.pi/agent/scripts/ws-proxy.sh --install (LieseOnLife/ai_config).
Host workspace-saje-liese workspace-saje-liese-*
    ProxyCommand '${script//$q/$q\\$q$q}' '%n' '%h' '%p'
EOF
    echo "wrote $conf"; exit 0
  fi
  rm -f "$tmp"; exit 1
fi

(($# == 3)) || { echo "usage: ws-proxy.sh <ssh name> <host> <port> | --install" >&2; exit 2; }
ws=${1#workspace-}
mark="$MARKS/paused-$ws"
# Only a well-formed workspace name has a mark; anything else goes straight to the workspaces CLI.
if [[ "$1" == workspace-* && "$ws" =~ ^[a-z0-9][a-z0-9-]*$ && -f "$mark" ]] \
  && ps -o args= -p "$PPID" 2>/dev/null | grep -qiE '(^|[[:space:]])-o[[:space:]]*batchmode[=[:space:]]+yes([[:space:]]|$)'; then
  # Rate-limit the check to once a minute; a mark dated in the future counts as due. macOS stat:
  # GNU coreutils' stat may come first on PATH and reads -f differently.
  mtime=$(/usr/bin/stat -f %m "$mark" 2>/dev/null) || mtime=0
  age=$(( $(date +%s) - mtime ))
  if (( age < 0 || age >= 60 )); then
    touch -c "$mark"
    state=$(workspaces list 2>/dev/null </dev/null | WS="$ws" awk 'f && $1 == ENVIRON["WS"] { print $3; exit } /^NAME/ { f = 1 }')
    [[ "$state" == PROVISIONED ]] && { rm -f "$mark"; exec workspaces resume-if-paused -- "$@"; }
  fi
  [[ -f "$mark" ]] || exec workspaces resume-if-paused -- "$@"
  echo "workspace $ws was paused by agent-supervisor; resume it with: workspaces resume $ws" >&2
  exit 1
fi
exec workspaces resume-if-paused -- "$@"
