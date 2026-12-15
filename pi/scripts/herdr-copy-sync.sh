#!/usr/bin/env bash
# herdr-copy-sync.sh — Keep the internal copy of herdr-workstreams up to date, through PRs.
#
# Usage: herdr-copy-sync.sh [--dry-run | --install | --uninstall]
#   No flag: one pass. Each PR merged into main in the real repo (LieseOnLife/herdr-workstreams)
#   that the copy (ddoghq-sandbox/herdr-workstreams) doesn't have yet gets a PR there, identical
#   to the original: its merge commit is pushed under the original's branch name, and the PR into
#   the copy's main carries the original's title and description, unchanged. Saje merges it; the
#   copy deletes the branch on merge. --dry-run: say what a pass would do and change nothing.
#   --install: a pass every 15 minutes through launchd while the laptop is awake. --uninstall:
#   stop that.
#
# A copy PR stands for original #N when it uses #N's branch name. Older copies are recognized by
# their sync/pr-<N> or copied/pr-<N> branch, or by a first description line linking #N. PRs merged
# into another branch reach main through a later PR, so they get none.

set -uo pipefail

# The HERDR_COPY_* overrides exist for testing against scratch repos.
SOURCE="${HERDR_COPY_SOURCE:-LieseOnLife/herdr-workstreams}"
COPY="${HERDR_COPY_TARGET:-ddoghq-sandbox/herdr-workstreams}"
SOURCE_USER="${HERDR_COPY_SOURCE_USER:-LieseOnLife}"
COPY_USER="${HERDR_COPY_TARGET_USER:-saje-liese_ddog}"
SOURCE_URL="${HERDR_COPY_SOURCE_URL:-https://github.com/$SOURCE.git}"
COPY_URL="${HERDR_COPY_TARGET_URL:-https://github.com/$COPY.git}"
STATE="${HERDR_COPY_STATE:-$HOME/.local/state/herdr-copy-sync}"
LABEL="com.lieseonlife.herdr-copy-sync"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
dry=false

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
  <key>StartInterval</key><integer>900</integer>
  <key>RunAtLoad</key><true/>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>StandardOutPath</key><string>$STATE/last-run.log</string>
  <key>StandardErrorPath</key><string>$STATE/last-run.log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed: syncs every 15 min; log in $STATE/last-run.log"
    exit ;;
  --uninstall)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    rm -f "$PLIST" && echo "uninstalled"
    exit ;;
  --dry-run) dry=true ;;
  -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") ;;
  *) echo "error: unknown argument: $1" >&2; exit 2 ;;
esac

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

# Run a command as a gh account. The token goes through the environment, never a command line.
as() {
  local user=$1; shift
  ( GH_TOKEN=$(gh auth token --user "$user") || exit 1
    export GH_TOKEN GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1
    "$@" )
}
# git over HTTPS as a gh account, through gh's credential helper. Saje's ~/.gitconfig rewrites
# GitHub URLs to SSH, and the SSH agent can wait on an approval nobody answers under launchd, so
# the user and system configs are left out.
git_as() {
  local user=$1; shift
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_TERMINAL_PROMPT=0 \
    as "$user" git -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"
}

echo "$(date '+%F %T') pass$($dry && echo ' (dry run)')"
status=0

# The copy PR's request, from the original's `gh pr view` JSON on stdin: the same title and body.
payload() {  # <branch>
  jq --arg head "$1" '{title, head: $head, base: "main", maintainer_can_modify: false, body: (.body // "")}'
}

# Original numbers the copy already stands for, plus ones found already in its main.
src_re=${SOURCE//./\\\\.}
if ! copies=$(as "$COPY_USER" gh api --paginate "repos/$COPY/pulls?state=all&per_page=100" \
    --jq ".[] | \"\(.head.ref)\t\((.body // \"\") | split(\"\n\")[0] // \"\" | (capture(\"$src_re#(?<n>[0-9]+)\").n // \"\"))\"" 2>&1); then
  echo "  can't list $COPY's PRs: ${copies:0:300}"; exit 1
fi

# PRs merged into the original's main, oldest first: "<number> <merge commit> <branch>".
if ! merged=$(as "$SOURCE_USER" gh pr list -R "$SOURCE" --state merged --base main --limit 200 \
    --json number,mergedAt,mergeCommit,headRefName --jq 'sort_by(.mergedAt, .number) | .[] | "\(.number) \(.mergeCommit.oid) \(.headRefName)"' 2>&1); then
  echo "  can't list $SOURCE's merged PRs: ${merged:0:300}"; exit 1
fi
have=$(while IFS=$'\t' read -r head linked; do
  [[ -n "$linked" ]] && echo "$linked"
  [[ "$head" =~ ^(sync|copied)/pr-([0-9]+)$ ]] && echo "${BASH_REMATCH[2]}"
  while read -r n _ branch; do [[ -n "$n" && "$branch" == "$head" ]] && echo "$n"; done <<<"$merged"
done <<<"$copies")
[[ -f "$STATE/in-main" ]] && have+=$'\n'$(cat "$STATE/in-main")
todo=$(while read -r n oid branch; do
  [[ -n "$n" ]] && ! grep -qx "$n" <<<"$have" && echo "$n $oid $branch"
done <<<"$merged")

if [[ -z "$todo" ]]; then
  echo "  up to date"
else
  [[ -d "$STATE/src.git" ]] || git init -q --bare "$STATE/src.git"
  if ! git_as "$SOURCE_USER" -C "$STATE/src.git" fetch -q "$SOURCE_URL" "+refs/heads/main:refs/heads/main"; then
    echo "  can't fetch $SOURCE"; exit 1
  fi
fi

# Stop at the first failure, so a later PR never takes an earlier one's place in the copy.
while read -r n oid branch; do
  [[ -z "$n" ]] && continue
  if ! view=$(as "$SOURCE_USER" gh pr view "$n" -R "$SOURCE" --json title,body 2>&1); then
    echo "  #$n: can't read it: ${view:0:300}"; status=1; break
  fi
  title=$(jq -r .title <<<"$view")
  if $dry; then echo "  would open a PR for #$n from ${oid:0:7} as $branch: $title"; continue; fi
  if ! git_as "$COPY_USER" -C "$STATE/src.git" push -q -f "$COPY_URL" "$oid:refs/heads/$branch"; then
    echo "  #$n: push failed"; status=1; break
  fi
  if out=$(payload "$branch" <<<"$view" | as "$COPY_USER" gh api "repos/$COPY/pulls" -X POST --input - 2>&1); then
    got=$(jq -r .number <<<"$out")
    echo "  #$n → $COPY#$got: $title"
  elif grep -q "A pull request already exists" <<<"$out"; then
    echo "  #$n: $COPY already has an open PR from $branch"
  else
    # Nothing opened: drop the branch. "No commits" means a later sync PR already brought it in.
    if ! git_as "$COPY_USER" -C "$STATE/src.git" push -q "$COPY_URL" ":refs/heads/$branch"; then
      echo "  #$n: couldn't delete $branch on $COPY"; status=1; break
    fi
    if grep -q "No commits between" <<<"$out"; then
      echo "$n" >>"$STATE/in-main"; echo "  #$n: already in $COPY's main"
    else
      echo "  #$n: couldn't open the PR: ${out:0:300}"; status=1; break
    fi
  fi
done <<<"$todo"

# away-check.sh reads this to tell a working sync from a stuck one.
(( status == 0 )) && ! $dry && touch "$STATE/last-ok"
exit "$status"
