#!/usr/bin/env bash
# vault-ws-sync.sh — Keep a notes-only copy of the Obsidian vault on each Datadog Workspace,
# and bring the notes agents write there back to the laptop.
#
# Usage: vault-ws-sync.sh [--install | --uninstall]
#   No flag: one sync pass. For each running workspace: pull notes changed there, then push
#   notes changed here. --install: run a pass every 5 minutes through launchd while the
#   laptop is awake. --uninstall: stop that.
#
# Workspace agents always write to their copy at ~/Obsidian/Tech-2, so a note never waits on
# the laptop; the next pass after the laptop wakes delivers it. Obsidian Sync takes it from
# there. Only *.md and *.base files move, and deletions never do. When both sides changed a
# note, the newer copy wins and the other is kept in ~/.local/state/vault-ws-sync/backups/.

set -uo pipefail

# The VAULT_WS_SYNC_* overrides exist for testing against scratch folders.
VAULT="${VAULT_WS_SYNC_LOCAL:-$HOME/Obsidian/Tech-2}"
REMOTE_VAULT="${VAULT_WS_SYNC_REMOTE:-Obsidian/Tech-2}"   # relative to the workspace home
STATE="${VAULT_WS_SYNC_STATE:-$HOME/.local/state/vault-ws-sync}"
LABEL="com.lieseonlife.vault-ws-sync"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

case "${1:-}" in
  --install)
    script=$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")
    mkdir -p "$(dirname "$PLIST")" "$STATE"
    cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$script</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/opt/dogbrew/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>StandardOutPath</key><string>$STATE/last-run.log</string>
  <key>StandardErrorPath</key><string>$STATE/last-run.log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed: syncs every 5 min; log in $STATE/last-run.log"
    exit ;;
  --uninstall)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    rm -f "$PLIST" && echo "uninstalled"
    exit ;;
  -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") ;;
  *) echo "error: unknown argument: $1" >&2; exit 2 ;;
esac

[[ -d "$VAULT" ]] || { echo "error: no vault at $VAULT" >&2; exit 1; }
mkdir -p "$STATE"
# One pass at a time (macOS has no flock).
mkdir "$STATE/lock" 2>/dev/null || { echo "$(date '+%F %T') another pass is running"; exit 0; }
trap 'rmdir "$STATE/lock"' EXIT

filters=(--prune-empty-dirs --exclude='.obsidian/' --exclude='.trash/'
         --include='*/' --include='*.md' --include='*.base' --exclude='*')
ssh_cmd="ssh -o BatchMode=yes -o ConnectTimeout=20"
stamp=$(date '+%Y%m%d-%H%M%S')
status=0

# The notes on the laptop, one relative path per line, sorted (for comm).
laptop_notes() {
  (cd "$VAULT" && find . \( -name .obsidian -o -name .trash \) -prune -o -type f \( -name '*.md' -o -name '*.base' \) -print) \
    | sed 's|^\./||' | LC_ALL=C sort
}

: >"$STATE/last-run.log"   # launchd appends here; keep only the latest pass
echo "$(date '+%F %T') pass"
# Only running workspaces: connecting to a paused one would resume it.
while read -r name; do
  host="workspace-$name"
  seen="$STATE/seen-$name"   # laptop notes after the last good pass with this workspace
  if ! $ssh_cmd "$host" "mkdir -p ~/$REMOTE_VAULT" </dev/null; then
    echo "  $name: unreachable; notes stay on the workspace until the next pass"; status=1; continue
  fi
  # Notes deleted or renamed on the laptop since the last pass: back up the workspace copy,
  # then delete it there, so the pull below can't bring them back.
  gone=0
  if [[ -f "$seen" ]]; then
    laptop_notes | LC_ALL=C comm -23 "$seen" - >"$STATE/gone"
    gone=$(wc -l <"$STATE/gone" | tr -d ' ')
    if (( gone > 200 )); then
      # A vault that vanished mid-pass looks like mass deletion; leave the workspace copy alone.
      echo "  $name: $gone notes missing on the laptop since the last pass; not deleting them there"; gone=0; status=1
    elif (( gone > 0 )); then
      rsync -a --files-from="$STATE/gone" -e "$ssh_cmd" "$host:$REMOTE_VAULT/" "$STATE/backups/$stamp/$name-deleted/" </dev/null 2>/dev/null
      tr '\n' '\0' <"$STATE/gone" | $ssh_cmd "$host" "cd ~/$REMOTE_VAULT && xargs -0 rm -f --" || status=1
    fi
  fi
  # Pull before push, so a note written there can't be overwritten by an older copy from here.
  rsync -a -8 --update --itemize-changes -e "$ssh_cmd" "${filters[@]}" \
    --backup --backup-dir="$STATE/backups/$stamp/$name" \
    "$host:$REMOTE_VAULT/" "$VAULT/" </dev/null >"$STATE/pull.out"
  pull_rc=$?
  rsync -a --update --itemize-changes -e "$ssh_cmd" "${filters[@]}" \
    "$VAULT/" "$host:$REMOTE_VAULT/" </dev/null >"$STATE/push.out"
  push_rc=$?
  pulled=$(grep -c '^>f' "$STATE/pull.out")
  pushed=$(grep -c '^<f' "$STATE/push.out")
  grep '^>f' "$STATE/pull.out" | sed 's/^[^ ]* /    ← /'
  echo "  $name: pulled $pulled, pushed $pushed, removed $gone deleted on the laptop (rsync exit $pull_rc/$push_rc)"
  if (( pull_rc == 0 && push_rc == 0 )); then laptop_notes >"$seen"; else status=1; fi
done < <(workspaces list 2>/dev/null | awk 'f && $3 == "PROVISIONED" { print $1 } /^NAME/ { f = 1 }')

# Overwritten laptop copies are kept two weeks.
find "$STATE/backups" -mindepth 1 -maxdepth 1 -mtime +14 -exec rm -rf {} + 2>/dev/null

exit "$status"
