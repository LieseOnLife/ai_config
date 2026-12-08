#!/usr/bin/env bash
# herdr-copy-sync.sh — Keep the internal copy of herdr-workstreams up to date, through PRs.
#
# Usage: herdr-copy-sync.sh [--dry-run | --install | --uninstall]
#   No flag: one pass. Each PR merged into main in the real repo (LieseOnLife/herdr-workstreams)
#   that the copy (ddoghq-sandbox/herdr-workstreams) doesn't have yet gets a PR there: its merge
#   commit is pushed as sync/pr-<N>, and the PR into the copy's main carries the original's title
#   and description. Saje merges it; the copy deletes the branch on merge. --dry-run: say what a
#   pass would do and change nothing. --install: a pass every 15 minutes through launchd while
#   the laptop is awake. --uninstall: stop that.
#
# A copy PR stands for original #N when the first line of its description links #N; the history
# copies and every sync PR start that way. PRs merged into another branch reach main through a
# later PR, so they get none. When the copy's numbers drift from the original's, bare #123
# references in a copied description are rewritten to link the original.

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

# The copy PR's request, from the original's `gh pr view` JSON on stdin: a line linking the
# original, then its description. With drift=true, bare #123s outside code are relinked to the
# original; owner/repo#123, URL fragments, entities (&#39;) and code spans are left alone.
payload() {  # <drift true|false> <number> <merge commit> <branch>
  jq --arg src "$SOURCE" --arg n "$2" --arg sha "${3:0:7}" --arg head "$4" --argjson drift "$1" '
    def outside(f; d): split(d) | to_entries | map(if .key % 2 == 0 then (.value | f) else .value end) | join(d);
    def relink: outside(outside(gsub("(?<![A-Za-z0-9_/#&?=-])#(?<k>[0-9]+)\\b"; "\($src)#\(.k)"); "`"); "```");
    (.body // "") as $b
    | {title, head: $head, base: "main", maintainer_can_modify: false,
       body: ("> 📦 **Synced from [\($src)#\($n)](\(.url))**, merged \(.mergedAt[:10]) as `\($sha)`. "
              + "Merge this to bring this copy'"'"'s `main` up to date with the original.\n\n---\n\n"
              + (if $drift then $b | relink else $b end))}'
}
# Relink a copy PR whose number differs from its original's.
relink() {  # <original number> <copy number> [merge commit]
  local view
  view=$(as "$SOURCE_USER" gh pr view "$1" -R "$SOURCE" --json title,body,url,mergedAt) || return 1
  payload true "$1" "${3:-0000000}" "sync/pr-$1" <<<"$view" | jq '{body}' \
    | as "$COPY_USER" gh api "repos/$COPY/pulls/$2" -X PATCH --input - >/dev/null
}

# Relinks that failed on an earlier pass: "<original> <copy> <merge commit>" per line.
if ! $dry && [[ -s "$STATE/relink" ]]; then
  : >"$STATE/relink.next"
  while read -r n got oid; do
    if relink "$n" "$got" "$oid"; then echo "  #$n: relinked $COPY#$got"
    else echo "$n $got $oid" >>"$STATE/relink.next"; echo "  #$n: relinking $COPY#$got failed again"; status=1; fi
  done <"$STATE/relink"
  mv "$STATE/relink.next" "$STATE/relink"
fi

# Original numbers the copy already stands for, plus ones found already in its main.
src_re=${SOURCE//./\\\\.}
if ! have=$(as "$COPY_USER" gh api --paginate "repos/$COPY/pulls?state=all&per_page=100" \
    --jq ".[] | (.body // \"\") | split(\"\n\")[0] // \"\" | capture(\"$src_re#(?<n>[0-9]+)\") | .n" 2>&1); then
  echo "  can't list $COPY's PRs: ${have:0:300}"; exit 1
fi
[[ -f "$STATE/in-main" ]] && have+=$'\n'$(cat "$STATE/in-main")

# PRs merged into the original's main, oldest first: "<number> <merge commit>".
if ! merged=$(as "$SOURCE_USER" gh pr list -R "$SOURCE" --state merged --base main --limit 200 \
    --json number,mergedAt,mergeCommit --jq 'sort_by(.mergedAt, .number) | .[] | "\(.number) \(.mergeCommit.oid)"' 2>&1); then
  echo "  can't list $SOURCE's merged PRs: ${merged:0:300}"; exit 1
fi
todo=$(while read -r n oid; do
  [[ -n "$n" ]] && ! grep -qx "$n" <<<"$have" && echo "$n $oid"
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
while read -r n oid; do
  [[ -z "$n" ]] && continue
  if ! view=$(as "$SOURCE_USER" gh pr view "$n" -R "$SOURCE" --json title,body,url,mergedAt 2>&1); then
    echo "  #$n: can't read it: ${view:0:300}"; status=1; break
  fi
  title=$(jq -r .title <<<"$view")
  if $dry; then echo "  would open a PR for #$n from ${oid:0:7}: $title"; continue; fi
  branch="sync/pr-$n"
  if ! git_as "$COPY_USER" -C "$STATE/src.git" push -q -f "$COPY_URL" "$oid:refs/heads/$branch"; then
    echo "  #$n: push failed"; status=1; break
  fi
  if out=$(payload false "$n" "$oid" "$branch" <<<"$view" | as "$COPY_USER" gh api "repos/$COPY/pulls" -X POST --input - 2>&1); then
    got=$(jq -r .number <<<"$out")
    if [[ "$got" != "$n" ]] && ! relink "$n" "$got" "$oid"; then
      echo "$n $got $oid" >>"$STATE/relink"
      echo "  #$n: opened $COPY#$got, but couldn't relink its #references; the next pass retries"; status=1
    fi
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
