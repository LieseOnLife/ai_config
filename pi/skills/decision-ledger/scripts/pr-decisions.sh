#!/usr/bin/env bash
# pr-decisions.sh — list the calls recorded in PR descriptions, so none stays only there.
#
# Usage: pr-decisions.sh [--as <gh user>] <owner/repo> <pr number>...
#   --as: run gh as that account through ~/.pi/agent/skills/wtf/scripts/gh-as.sh
#         (saje-liese_ddog for ddoghq repos).
#
# Prints one tab-separated line per call:
#   <owner/repo>#<n>  <PR state>  <bullet>
# for every bullet under a "Decisions I made" or "Accepted risks" heading, and every accepted
# risk written as a **Accepted risks:** label: the label's own line when the risk follows it,
# else the bullets under it ("none" prints nothing).
# A PR it can't read prints "<owner/repo>#<n>  UNREADABLE  <reason>".
set -uo pipefail

gh_cmd=(gh)
if [[ "${1:-}" == --as ]]; then
  [[ -n "${2:-}" ]] || { echo "pr-decisions.sh: --as needs a gh user" >&2; exit 2; }
  gh_cmd=("$HOME/.pi/agent/skills/wtf/scripts/gh-as.sh" "$2")
  shift 2
fi
repo=${1:-}
shift || true
[[ -n "$repo" && $# -gt 0 ]] || { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0" >&2; exit 2; }

for n in "$@"; do
  if ! json=$("${gh_cmd[@]}" pr view "$n" -R "$repo" --json state,body 2>&1); then
    printf '%s#%s\tUNREADABLE\t%s\n' "$repo" "$n" "$(printf '%s' "$json" | head -n 1)"
    continue
  fi
  state=$(jq -r .state <<<"$json")
  jq -r .body <<<"$json" | tr -d '\r' | awk -v id="$repo#$n" -v state="$state" '
    function indent(s) { match(s, /^[[:space:]]*/); return RLENGTH }
    function out(s) { print id "\t" state "\t" s }
    function level(s) { match(s, /^#+/); return RLENGTH }
    # A section runs until the next heading at its own level or above; its subheadings, including
    # a nested Accepted risks or Decisions I made heading, stay in it.
    /^#+ .*(Decisions I made|[Aa]ccepted risks)/ { if (!section || level($0) <= section) section = level($0); risk = 0; next }
    /^#+ / { if (section && level($0) <= section) section = 0; risk = 0; next }
    { bullet = ($0 ~ /^[[:space:]]*([-*]|[0-9]+\.)[[:space:]]/) }
    /[Aa]ccepted risks:?\*\*/ {
      rest = $0; sub(/.*[Aa]ccepted risks:?\*\*:?[[:space:]]*/, "", rest)
      if (tolower(rest) ~ /^none/) { risk = 0; next }
      if (rest != "") { out($0); risk = 0; next }
      # A bare label: its risks are the bullets under it.
      risk = 1; label_bullet = bullet; label_indent = indent($0); next
    }
    # The block runs over blank lines and the indented continuation lines of its bullets, and ends
    # at the first line that is not one of its bullets: a paragraph or the next **label** at the
    # level of the label, or, under a bulleted label, the next bullet at that level.
    risk && /^[[:space:]]*$/ { next }
    risk {
      if (bullet && (!label_bullet || indent($0) > label_indent)) { out($0); next }
      if (!bullet && indent($0) > label_indent) { next }
      risk = 0
    }
    section && bullet { out($0) }
  '
done
