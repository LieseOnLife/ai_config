#!/usr/bin/env bash
# away-check.sh — Check every login and signing path an unattended agent needs.
#
# Usage: away-check.sh [--no-ws] [--logins]
#   Run it before you leave, or when an agent hits an auth error, to see every
#   broken login at once instead of one stop at a time.
#   --no-ws: skip the Datadog Workspace checks (used when it runs on one).
#   --logins: logins and signing only, on this machine (agent-supervisor.sh uses it).
#
# Prints one line per check: ✓ ok, ! warning, ✗ broken (with the fix).
# Exit codes: 0 nothing broken, 1 at least one ✗.
# Not covered: MCP server logins (Slack, Gmail, Atlassian, ...); test those
# from omp with /mcp.

set -uo pipefail

check_ws=true
logins_only=false
for arg in "$@"; do
  case "$arg" in
    --no-ws) check_ws=false ;;
    --logins) logins_only=true; check_ws=false ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown argument: $arg" >&2; exit 2 ;;
  esac
done

broken=0
ok()   { printf '✓ %s\n' "$1"; }
warn() { printf '! %s\n' "$1"; }
bad()  { printf '✗ %s\n    fix: %s\n' "$1" "$2"; broken=1; }
# Bounded, with no stdin, so a login prompt fails instead of hanging (macOS has no `timeout`).
run() { local secs=$1; shift; with_stdin "$secs" "$@" </dev/null; }
with_stdin() { local secs=$1; shift; perl -e 'alarm shift; exec @ARGV or exit 127' "$secs" "$@"; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# GitHub CLI: every account it knows must still have a working token.
if command -v gh >/dev/null; then
  status=$(run 30 gh auth status --hostname github.com 2>&1)
  rc=$?
  users=$(sed -n 's/.*Logged in to github.com account \([^ ]*\).*/\1/p' <<<"$status")
  failed=$(sed -n 's/.*Failed to log in to github.com account \([^ ]*\).*/\1/p' <<<"$status")
  for u in $users; do ok "gh: $u"; done
  for u in $failed; do bad "gh: $u" "gh auth login --hostname github.com  (as $u)"; done
  if grep -q 'Failed to log in to github.com using token' <<<"$status"; then
    bad "gh: token in GH_TOKEN/GITHUB_TOKEN" "unset GH_TOKEN GITHUB_TOKEN, or replace the token"
  elif [[ -z "$users$failed" ]]; then
    bad "gh: no account" "gh auth login --hostname github.com"
  elif (( rc != 0 )) && [[ -z "$failed" ]]; then
    bad "gh: auth status failed" "gh auth status --hostname github.com"
  fi
fi

# ddtool: GitHub tokens for both orgs, and the Datadog login. Output holds tokens, so it's discarded.
if command -v ddtool >/dev/null; then
  for org in DataDog ddoghq; do
    if run 45 ddtool auth github token --org "$org" >/dev/null 2>&1; then ok "ddtool github: $org"
    else bad "ddtool github: $org" "ddtool auth github login --org $org"; fi
  done
  if run 45 ddtool auth token sdm --datacenter us1.ddbuild.io >/dev/null 2>&1; then ok "ddtool: Datadog login"
  else bad "ddtool: Datadog login" "ddtool auth login"; fi
fi

# Vault, when this machine uses it.
if command -v vault >/dev/null && [[ -n "${VAULT_ADDR:-}" ]]; then
  ttl=$(run 20 vault token lookup -format=json 2>/dev/null | jq -r '.data.ttl // empty')
  if [[ -z "$ttl" ]]; then bad "vault" "vault login -method=oidc"
  elif (( ttl < 8 * 3600 )); then warn "vault: token expires in $((ttl / 3600))h (renew: vault login -method=oidc)"
  else ok "vault: $((ttl / 3600))h left"; fi
fi

# Commit signing: sign a scratch file exactly the way git would.
if [[ "$(git config --get commit.gpgsign)" == true && "$(git config --get gpg.format)" == ssh ]]; then
  key=$(git config --get user.signingkey)
  key=${key#key::}
  program=$(git config --get gpg.ssh.program || echo ssh-keygen)
  if [[ "$key" == ssh-* ]]; then printf '%s\n' "$key" >"$tmp/signing.pub"; keyfile=$tmp/signing.pub
  else keyfile=${key/#\~/$HOME}; fi
  echo away-check >"$tmp/msg"
  if run 60 "$program" -Y sign -n git -f "$keyfile" "$tmp/msg" >/dev/null 2>&1; then ok "git commit signing"
  elif [[ "$(uname)" == Darwin ]]; then
    bad "git commit signing" "unlock 1Password and approve the prompt; in 1Password → Settings → Developer, let SSH approvals last until 1Password locks"
  else
    bad "git commit signing" "on the laptop: workspaces ssh-config <workspace>"
  fi
fi

# A background job is healthy when it's installed and its last clean pass is under 30 min old.
job_health() {  # <label> <installed?> <state dir> <script>
  if ! $2; then bad "$1: not installed" "~/.pi/agent/scripts/$4 --install"
  elif [[ -z "$(find "$3/last-ok" -mmin -30 2>/dev/null)" ]]; then
    bad "$1: no clean pass in 30 min" "read $3/last-run.log, then run ~/.pi/agent/scripts/$4"
  else ok "$1: last clean pass $(( ($(date +%s) - $(date -r "$3/last-ok" +%s)) / 60 )) min ago"; fi
}
launchd_has() { launchctl print "gui/$(id -u)/$1" >/dev/null 2>&1 && echo true || echo false; }
cron_has() { crontab -l 2>/dev/null | grep -q "# $1" && echo true || echo false; }
# Turns the supervisor saw cut off by a restart (Herdr re-ran the pane's command instead).
lost_turns() {
  local f="$HOME/.local/state/agent-supervisor/lost" session where
  [[ -s "$f" ]] || return 0
  while IFS=$'\t' read -r session where _; do
    bad "lost turn in $where" "omp --restore '$session'  (in a terminal of its own)"
  done <"$f"
}

# Laptop: local agents stop when the Mac sleeps, workspace notes reach the vault only through
# vault-ws-sync.sh, and agent-supervisor.sh restarts agents that die.
if ! $logins_only && [[ "$(uname)" == Darwin ]]; then
  if pmset -g batt | grep -q "AC Power"; then ok "power: on AC (local agents still stop if the lid closes)"
  else warn "power: on battery; local agents stop when the Mac sleeps, so run long work on the workspace"; fi
  job_health "vault sync to workspaces" "$(launchd_has com.lieseonlife.vault-ws-sync)" "$HOME/.local/state/vault-ws-sync" vault-ws-sync.sh
  job_health "agent supervisor" "$(launchd_has com.lieseonlife.agent-supervisor)" "$HOME/.local/state/agent-supervisor" agent-supervisor.sh
  job_health "herdr copy sync" "$(launchd_has com.lieseonlife.herdr-copy-sync)" "$HOME/.local/state/herdr-copy-sync" herdr-copy-sync.sh
  lost_turns
fi

# On a workspace (the laptop runs this script here with --no-ws): is anything still using it,
# and is its supervisor running?
if ! $logins_only && ! $check_ws && [[ "$(uname)" == Linux ]]; then
  agents=$(pgrep -a -x omp | grep -vc __omp_worker_daemon)
  if (( agents > 0 )); then ok "agents: $agents omp session(s) running"
  else warn "agents: none running; if you're done here, pause it (workspaces pause <name>) or delete it"; fi
  job_health "agent supervisor" "$(cron_has com.lieseonlife.agent-supervisor)" "$HOME/.local/state/agent-supervisor" agent-supervisor.sh
  lost_turns
fi

# Datadog Workspaces: list every one, and run this same script on each running one in a login
# shell so its PATH and VAULT_ADDR load. Paused ones are left alone: connecting would resume them.
if $check_ws && command -v workspaces >/dev/null; then
  if ! run 30 workspaces list >"$tmp/ws.list" 2>&1; then
    bad "workspaces list" "workspaces force-auth  (then rerun)"
  fi
  remote='if command -v zsh >/dev/null; then exec zsh -lc "bash -s -- --no-ws"; else exec bash -l -s -- --no-ws; fi'
  while read -r name region state age; do
    printf -- '— workspace %s (%s, %s, %s old)\n' "$name" "$state" "$region" "$age"
    if [[ "$state" != PROVISIONED ]]; then
      warn "  not running, so not checked; resume it with: workspaces resume $name"
      continue
    fi
    with_stdin 180 ssh -o BatchMode=yes -o ConnectTimeout=30 "workspace-$name" "$remote" <"$0" >"$tmp/ws.out" 2>&1
    rc=$?
    sed 's/^/  /' "$tmp/ws.out"
    case $rc in
      0) ;;
      1) broken=1 ;;  # the remote run reported its own ✗ lines
      *) bad "workspace $name: unreachable or timed out (exit $rc)" "workspaces resume $name, then workspaces force-auth $name" ;;
    esac
  done < <(awk 'f && NF >= 4 { print $1, $2, $3, $NF } /^NAME/ { f = 1 }' "$tmp/ws.list")
fi

exit "$broken"
