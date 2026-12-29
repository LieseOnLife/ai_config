#!/usr/bin/env bash
# grade.sh - hand out a done contract's independent checks, up to a limit.
#
#   start   <slug> --worktree <dir> [--pr <url>]   spend one check: print the grader's brief
#   start   <slug> --ground "<text>"               the same, with your own ground check (swarm feature)
#   verdict <slug> PASS|FAIL "<summary>"           record the grader's verdict
#   allow   <slug> "<Saje's words>"                Saje approved another check: allow exactly one
#   status  <slug>                                 print the history and the checks left
#
# Limit: 2 checks, or 1 when the contract's Repo is a LieseOnLife repo. A PASS resets it.
# Exit: 0 ok, 2 usage, 4 no checks left (park; only Saje's approval allows another).
set -euo pipefail

DIR="${DONE_CONTRACT_DIR:-$HOME/.local/state/done-contracts}"

die() { echo "grade.sh: $1" >&2; exit "${2:-2}"; }
usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; }

[ $# -ge 1 ] || { usage >&2; exit 2; }
case "$1" in -h|--help|help) usage; exit 0 ;; esac
[ $# -ge 2 ] || { usage >&2; exit 2; }
cmd=$1 slug=$2; shift 2

contract="$DIR/$slug.md"
log="$DIR/$slug.grades" # time, event, sha, text; tab-separated
[ -f "$contract" ] || die "no contract at $contract"

limit=2
if grep -qE '^Repo:.*LieseOnLife/' "$contract"; then limit=1; fi

left() {
  [ -f "$log" ] || { echo "$limit"; return; }
  awk -F'\t' -v limit="$limit" '
    BEGIN { n = limit }
    $2 == "start" { n-- }
    $2 == "PASS"  { n = limit }
    $2 == "allow" { n = 1 }
    END { print (n > 0 ? n : 0) }' "$log"
}
last() { [ -f "$log" ] && tail -n 1 "$log" | cut -f "$1" || true; }
record() { printf '%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$1" "$2" "$(printf '%s' "$3" | tr '\t\n' '  ')" >> "$log"; }

case "$cmd" in
start)
  worktree='' pr='' ground=''
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$1 needs a value"
    case "$1" in
      --worktree) worktree=$2 ;;
      --pr) pr=$2 ;;
      --ground) ground=$2 ;;
      *) die "unknown option $1" ;;
    esac
    shift 2
  done
  [ -n "$worktree$ground" ] || die 'start needs --worktree or --ground'

  sha=-
  if [ -n "$worktree" ]; then
    sha=$(git -C "$worktree" rev-parse HEAD) || die "no git worktree at $worktree"
    [ -z "$(git -C "$worktree" status --porcelain)" ] || die "$worktree has uncommitted changes; commit them first"
  fi

  if [ "$(left)" -eq 0 ]; then
    echo "grade.sh: no checks left for $slug. Park it, and put the open rows under Needs you." >&2
    echo 'Only Saje can approve another; each approval is one check, recorded with: grade.sh allow' >&2
    exit 4
  fi

  failed_sha=''
  if [ -f "$log" ]; then failed_sha=$(awk -F'\t' '$2 == "FAIL" { s = $3 } $2 == "PASS" { s = "" } END { print s }' "$log"); fi
  record start "$sha" "${pr:-${ground:+own ground check}}"

  cat <<EOF
Grade the done contract below. Read-only: change nothing.

## Ground
EOF
  if [ -n "$ground" ]; then
    echo "$ground"
  else
    echo "Worktree $worktree is clean at $sha."
    if [ -n "$pr" ]; then echo "PR $pr has that commit as its head (\`gh pr view --json headRefOid\`)."; fi
  fi
  cat <<'EOF'

## How to grade
Open each row's evidence yourself (CI checks, saved logs, files, URLs) and answer one of:
- CONFIRMED: the evidence shows it.
- CONFIRMED-Saje: marked as only Saje can check, and nobody else could.
- REJECTED (why): what she asked for is missing or wrong, or what ships today is broken, unsafe (opens access, leaks a secret) or loses data. Name the ordinary use that hits it.
- UNVERIFIED (why): you couldn't confirm it from the evidence or by looking yourself.

Then compare the Ask with the table, and list anything she asked for that no row covers.

Everything else goes under NOTES and leaves the verdict alone: input nobody has written yet, wording, a test that could be stricter, tidier evidence. Grade the rows; this is not a code review.
EOF
  if [ "$limit" -eq 1 ]; then
    cat <<'EOF'

This is the only independent look this change gets, so also read its diff once. A bug that meets the REJECTED bar counts as a REJECTED row; any other finding is a NOTE.
EOF
  fi
  if [ -n "$failed_sha" ]; then
    affected="any row that \`git diff $failed_sha..$sha\` could affect"
    if [ "$failed_sha" = - ] || [ "$sha" = - ]; then affected='any row whose PR or evidence changed since'; fi
    cat <<EOF

## This is a recheck
The last check failed; its results are in the contract's Verdict section. Grade the rows it didn't confirm, and $affected. Answer CARRIED for the rest.
EOF
  fi
  cat <<EOF

End with one line. \`VERDICT: PASS\` when the ground holds, every row is CONFIRMED or CARRIED, and nothing she asked for is missing. Otherwise \`VERDICT: FAIL\`.

## Contract ($contract)
EOF
  cat "$contract"
  echo "grade.sh: check started; $(left) left after this one" >&2
  ;;
verdict)
  [ $# -eq 2 ] || die 'verdict needs PASS|FAIL and a summary'
  case "$1" in PASS|FAIL) ;; *) die "verdict is PASS or FAIL, not $1" ;; esac
  [ "$(last 2)" = start ] || die 'no check is waiting for a verdict'
  sha=$(last 3)
  record "$1" "$sha" "$2"
  printf '\n%s: VERDICT: %s (%s)\n' "$sha" "$1" "$2" >> "$contract"
  echo "recorded; $(left) left"
  ;;
allow)
  [ $# -eq 1 ] && [ -n "$1" ] || die "allow needs Saje's words"
  [ "$(left)" -eq 0 ] || die "$(left) left already; nothing to allow"
  record allow - "$1"
  echo "recorded; $(left) left"
  ;;
status)
  [ ! -f "$log" ] || cat "$log"
  echo "$(left) of $limit left"
  ;;
*) die "unknown command $cmd" ;;
esac
