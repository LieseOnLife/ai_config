#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash) — guards against silently opening oversized PRs.
# When a `gh pr create` would open a PR larger than Saje's budget (550 lines / 10
# files), it denies the command and tells the agent why. It never asks a person:
# an "ask" waits forever when nobody is at the laptop. The agent splits the PR, or,
# when it truly can't be split, reruns the command with `# pr-size-ok: <why>` at the end.
# Backstop for the small-PR discipline in ~/.claude/CLAUDE.md "Stacked PRs".
#
# Runs in non-interactive bash — Saje's zsh aliases are NOT loaded, so `cat`/`grep`
# here are the real binaries.
set -euo pipefail

input="$(cat)"
cmd="$(printf '%s' "$input" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("tool_input",{}).get("command",""))' 2>/dev/null || true)"
cwd="$(printf '%s' "$input" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("cwd",""))' 2>/dev/null || true)"

# Only fire on an actual `gh pr create`.
if ! printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])gh[[:space:]]+pr[[:space:]]+create([[:space:]]|$)'; then
  exit 0
fi

[ -n "$cwd" ] && cd "$cwd" 2>/dev/null || true

# Find the base branch to diff against.
base=""
for b in origin/main origin/master main master; do
  if git rev-parse --verify --quiet "$b" >/dev/null 2>&1; then base="$b"; break; fi
done
[ -z "$base" ] && exit 0

stat="$(git diff --shortstat "${base}...HEAD" 2>/dev/null || true)"
[ -z "$stat" ] && exit 0

files="$(printf '%s' "$stat" | grep -oE '[0-9]+ file' | grep -oE '[0-9]+' || true)"
ins="$(printf '%s' "$stat" | grep -oE '[0-9]+ insertion' | grep -oE '[0-9]+' || true)"
del="$(printf '%s' "$stat" | grep -oE '[0-9]+ deletion' | grep -oE '[0-9]+' || true)"
files=${files:-0}; ins=${ins:-0}; del=${del:-0}
lines=$((ins + del))

# Within budget, or the agent says why it can't be split: allow.
if [ "$lines" -le 550 ] && [ "$files" -le 10 ]; then
  exit 0
fi
if printf '%s' "$cmd" | grep -Eq '#[[:space:]]*pr-size-ok:[[:space:]]*[^[:space:]]'; then
  exit 0
fi

REASON="PR SIZE GUARD: this PR is ~${lines} changed lines across ${files} files vs ${base}, over Saje's budget (550 lines / 10 files). Split it into smaller stacked PRs (stacked-prs skill). Only if it genuinely can't be split (generated code, file moves, an unsafe intermediate state), rerun the same command with \`# pr-size-ok: <why>\` at the end, and put the size and the why in the PR description and your report."

python3 - "$REASON" <<'PY'
import json, sys
print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": sys.argv[1]
    }
}))
PY
exit 0
