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
# there. Only *.md and *.base files move. Notes deleted or renamed on the laptop are removed
# from the workspace copy; deletions there never reach the laptop. When both sides changed a
# note, the newer copy wins and the other is kept for 14 days in the backups folder of
# ~/.local/state/vault-ws-sync/ on whichever machine lost it. The captures note is laptop-authoritative.
# Decision ledgers go first, and each good push of them leaves its start time in the copy's
# .synced-at: every laptop edit to a ledger older than that has arrived (ledger.sh relies on it).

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
    <key>PATH</key><string>/opt/dogbrew/bin:/opt/dogbrew/shims/bin:/opt/homebrew/bin:$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin</string>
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
# One pass at a time (macOS has no flock). A lock whose owner died is taken over.
if ! mkdir "$STATE/lock" 2>/dev/null; then
  owner=$(cat "$STATE/lock/pid" 2>/dev/null)
  if [[ -n "$owner" ]] && kill -0 "$owner" 2>/dev/null; then echo "$(date '+%F %T') another pass is running"; exit 0; fi
  rm -rf "$STATE/lock"
  mkdir "$STATE/lock" 2>/dev/null || exit 0
fi
echo $$ >"$STATE/lock/pid"
trap 'rm -rf "$STATE/lock"' EXIT
# launchd appends every pass to last-run.log; start over once it passes 1 MB.
[[ -n "$(find "$STATE/last-run.log" -size +1024k 2>/dev/null)" ]] && : >"$STATE/last-run.log"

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
# Replace a file in one step, so a killed pass never leaves half of it.
save() { cat >"$1.tmp" && mv "$1.tmp" "$1"; }

echo "$(date '+%F %T') pass"
if ! workspaces list >"$STATE/workspaces" 2>&1; then
  echo "  workspaces list failed: $(head -1 "$STATE/workspaces")"; exit 1
fi
# Only running workspaces: connecting to a paused one would resume it.
while read -r name; do
  host="workspace-$name"
  seen="$STATE/seen-$name"   # laptop notes after the last good pass with this workspace
  # Make the copy's folder, prune its 14-day-old backups, and learn its home for --backup-dir.
  if ! remote_home=$($ssh_cmd "$host" "mkdir -p ~/$REMOTE_VAULT && find ~/.local/state/vault-ws-sync/backups -mindepth 1 -maxdepth 1 -mtime +14 -exec rm -rf {} + 2>/dev/null; printf %s \"\$HOME\"" </dev/null); then
    echo "  $name: unreachable; notes stay on the workspace until the next pass"; status=1; continue
  fi
  # Notes deleted or renamed on the laptop since the last pass: back up the workspace copy,
  # then delete it there, so the pull below can't bring them back.
  gone=0
  if [[ -f "$seen" ]]; then
    laptop_notes | LC_ALL=C comm -23 "$seen" - >"$STATE/gone"
    gone=$(wc -l <"$STATE/gone" | tr -d ' ')
    if (( gone > 200 )); then
      # A vault that vanished mid-pass looks like mass deletion. Skip this workspace entirely:
      # pulling now would copy every one of those notes back.
      echo "  $name: skipped, $gone notes missing on the laptop since the last pass (moved or deleted a big folder? delete $seen to accept)"
      status=1; continue
    elif (( gone > 0 )); then
      # Move them into the workspace's backups instead of deleting (openrsync, macOS's rsync,
      # has no --ignore-missing-args for a laptop-side backup of files that may be gone).
      aside="$remote_home/.local/state/vault-ws-sync/backups/$stamp-deleted"
      move_aside="cd ~/$REMOTE_VAULT && xargs -0 sh -c 'd=\$0; for f; do [ -e \"\$f\" ] || continue; mkdir -p \"\$d/\$(dirname \"\$f\")\" && mv -- \"\$f\" \"\$d/\$f\" || exit 1; done' '$aside'"
      if ! tr '\n' '\0' <"$STATE/gone" | $ssh_cmd "$host" "$move_aside"; then
        echo "  $name: skipped, couldn't move aside the notes deleted on the laptop"; status=1; continue
      fi
      # They're gone there now; a note an agent later writes at the same path is new.
      LC_ALL=C comm -23 "$seen" "$STATE/gone" | save "$seen"
    fi
  fi
  # Agents act on Saje's answers in the decision ledgers, so her edits must arrive. rsync compares
  # times to the second here: compare ledgers by content, and send them before the pull, which on a
  # same-second tie would replace the laptop's copy. A newer workspace copy is still left for the pull.
  touch "$STATE/push-began"; push_began=$(date +%s)
  rsync -a -c --update --prune-empty-dirs --itemize-changes -e "$ssh_cmd" --exclude='.obsidian/' --exclude='.trash/' \
    --include='*/' --include='* - Decision Ledger.md' --exclude='*' \
    --backup --backup-dir="$remote_home/.local/state/vault-ws-sync/backups/$stamp" \
    "$VAULT/" "$host:$REMOTE_VAULT/" </dev/null >"$STATE/push.out" \
    && $ssh_cmd "$host" "cd ~/$REMOTE_VAULT && echo $push_began >.synced-at.tmp && mv .synced-at.tmp .synced-at" </dev/null
  ledger_rc=$?
  # A ledger saved since then may tie with the copy just sent: leave ledgers to the next pass's push.
  no_pull=(--exclude='/Topics/🎣 Captures.md')
  if (( ledger_rc != 0 )) || [[ -n "$(find "$VAULT" -name '* - Decision Ledger.md' -newer "$STATE/push-began" -print -quit)" ]]; then
    no_pull+=(--exclude='* - Decision Ledger.md')
  fi
  # Pull before push, so a note written there can't be overwritten by an older copy from here.
  rsync -a -8 --update --itemize-changes -e "$ssh_cmd" "${no_pull[@]}" "${filters[@]}" \
    --backup --backup-dir="$STATE/backups/$stamp/$name" \
    "$host:$REMOTE_VAULT/" "$VAULT/" </dev/null >"$STATE/pull.out"
  pull_rc=$?
  rsync -a --update --itemize-changes -e "$ssh_cmd" --exclude='/Topics/🎣 Captures.md' --exclude='* - Decision Ledger.md' "${filters[@]}" \
    --backup --backup-dir="$remote_home/.local/state/vault-ws-sync/backups/$stamp" \
    "$VAULT/" "$host:$REMOTE_VAULT/" </dev/null >>"$STATE/push.out"
  push_rc=$?
  (( push_rc == 0 )) && push_rc=$ledger_rc
  if [[ -f "$VAULT/Topics/🎣 Captures.md" ]]; then
    # Unlike ordinary notes, a newer workspace copy must not override this one.
    rsync -a -c --itemize-changes -e "$ssh_cmd" --include='/Topics/' \
      --include='/Topics/🎣 Captures.md' --exclude='*' \
      --backup --backup-dir="$remote_home/.local/state/vault-ws-sync/backups/$stamp" \
      "$VAULT/" "$host:$REMOTE_VAULT/" </dev/null >>"$STATE/push.out"
    capture_push_rc=$?
    (( push_rc == 0 )) && push_rc=$capture_push_rc
  fi
  pulled=$(grep -c '^>f' "$STATE/pull.out")
  pushed=$(grep -c '^<f' "$STATE/push.out")
  grep '^>f' "$STATE/pull.out" | sed 's/^[^ ]* /    ← /'
  echo "  $name: pulled $pulled, pushed $pushed, removed $gone deleted on the laptop (rsync exit $pull_rc/$push_rc)"
  if (( pull_rc == 0 && push_rc == 0 )); then laptop_notes | save "$seen"; else status=1; fi
done < <(awk 'f && $3 == "PROVISIONED" { print $1 } /^NAME/ { f = 1 }' "$STATE/workspaces")

# Overwritten laptop copies are kept two weeks.
find "$STATE/backups" -mindepth 1 -maxdepth 1 -mtime +14 -exec rm -rf {} + 2>/dev/null
# Drain workspace corrections after the sync; a capture failure never fails the sync.
"${CAPTURE_SKILLS_DIR:-$HOME/.pi/agent/skills}/capture/scripts/capture.sh" drain || echo '  capture drain failed' >&2
# away-check.sh reads this to tell a working sync from a stuck one.
(( status == 0 )) && touch "$STATE/last-ok"
exit "$status"
