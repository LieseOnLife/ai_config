#!/usr/bin/env bash
# ledger.sh — find, create, and append to a project's decision ledger in the Obsidian vault.
#
# Usage:
#   ledger.sh path <project note>
#       print the ledger's path, creating the note if missing
#   ledger.sh add [--at "YYYY-MM-DD HH:MM"] <project note> <kind> <who> <call>
#       record one decision in decision order; print the ledger path and the line
#   ledger.sh whoami --model <model> [--role <role>] [--harness <name>] [--session <id>]
#       print this agent's <who>: "🤖 <role> (<harness> <model> · <session> · <machine>/<terminal>)"
#
# <kind>  an agent's call: flag | routine     a person's call: person | scope-up | scope-down
# <who>   an agent: what `whoami` prints;  Saje: "👤 Saje via <source>";  anyone else: "👥 <name> via <source>"
# <call>  "[<flag class>] <what was decided, and why> (<link>)", 250 characters at most
#         (two lines in Obsidian); a decision that needs more gets its own note, linked
# --at    when the call was made, if not now (a relayed or backfilled call): "YYYY-MM-DD HH:MM"
#         in US Eastern, or an ISO time with a zone (a status line's 2026-12-10T14:12:00Z)
#
# Each kind is an Obsidian checkbox whose status the vault's Tasks plugin marks NON_TASK, so no
# task query picks it up: [f] open flag, [w] flag Saje kept, [c] flag Saje changed, [i] routine,
# ["] a person's call, [u] scope added, [d] scope cut. Times are US Eastern on every machine
# (DECISION_LEDGER_TZ overrides). A Datadog project note (under Datadog/Projects/) gets its ledger
# in Datadog/Projects/Project Details/, which the project's Project Details table lists; any other
# note gets it alongside. A new ledger is made from the vault template
# Extras/Templates/🌳 Decision Ledger.md. DECISION_LEDGER_VAULT overrides the vault (for tests).
set -euo pipefail

VAULT="${DECISION_LEDGER_VAULT:-$HOME/Obsidian/Tech-2}"
export TZ="${DECISION_LEDGER_TZ:-America/New_York}"

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0" >&2; exit 2; }
die() { echo "ledger.sh: $*" >&2; exit 2; }

ledger_path() {  # <project note> → ledger path on stdout
  local note=$1
  [[ "$note" == /* ]] || note="$VAULT/$note"
  [[ -f "$note" ]] || { echo "ledger.sh: no project note at $note" >&2; exit 1; }
  local base dir title
  base=$(basename "$note" .md)
  dir=$(dirname "$note")
  # Drop the leading emoji and spaces: "📽️ CAVM AWS Org Account Transfer" → "CAVM AWS Org Account Transfer".
  title=$(printf '%s' "$base" | perl -CS -pe 's/^[^\p{L}\p{N}]+//')
  [[ "$dir" == "$VAULT/Datadog/Projects" ]] && dir="$VAULT/Datadog/Projects/Project Details"
  local ledger="$dir/🌳 $title - Decision Ledger.md"
  if [[ ! -f "$ledger" ]]; then
    local template="$VAULT/Extras/Templates/🌳 Decision Ledger.md"
    [[ -f "$template" ]] || { echo "ledger.sh: the ledger template is missing: $template" >&2; exit 1; }
    mkdir -p "$dir"
    # Fill the template's Templater tags the way Templater would for a note made by hand.
    NAME="🌳 $title - Decision Ledger" PROJECT="$base" CREATED="$(date '+%Y-%m-%d %H:%M:%S')" \
      perl -pe '
        s/<% tp\.file\.title %>/$ENV{NAME}/g;
        s/<% tp\.file\.creation_date\("YYYY-MM-DD HH:mm:ss"\) %>/$ENV{CREATED}/g;
        s/^project:[ \t]*$/project: "[[$ENV{PROJECT}]]"/;
      ' "$template" >"$ledger"
  fi
  printf '%s\n' "$ledger"
}

cmd=${1:-}
shift || true
case "$cmd" in
  whoami)
    model='' role='' harness='' session=''
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --model) model=${2:-}; shift 2 || usage ;;
        --role) role=${2:-}; shift 2 || usage ;;
        --harness) harness=${2:-}; shift 2 || usage ;;
        --session) session=${2:-}; shift 2 || usage ;;
        *) usage ;;
      esac
    done
    [[ -n "$model" ]] || die "whoami needs --model: your model, from your system prompt"
    if [[ -z "$harness" ]]; then
      if [[ "${OMPCODE:-}" == 1 ]]; then harness=omp
      elif [[ -n "${PI_SESSION_ID:-}" ]]; then harness=pi
      elif [[ -n "${CODEX_THREAD_ID:-}" ]]; then harness=codex
      elif [[ -n "${CLAUDECODE:-}" ]]; then harness=claude
      else harness=unknown-harness
      fi
    fi
    [[ -n "$session" ]] || session=${PI_SESSION_ID:-${CODEX_THREAD_ID:-${CLAUDE_SESSION_ID:-unknown}}}
    [[ "$(uname -s)" == Darwin ]] && machine=laptop || machine=$(hostname -s)
    # Short forms keep a ledger line to two: the model without its gateway path, and the session
    # ID's last 12 characters, its random part (UUIDv7 IDs share their time prefix), which
    # `fd <them> ~/.omp/agent/sessions` finds.
    (( ${#session} > 12 )) && session=${session: -12}
    id="$harness ${model##*/} · $session · $machine/${HC_TERMINAL_ID:-no-terminal}"
    if [[ -n "$role" ]]; then printf '🤖 %s (%s)\n' "$role" "$id"; else printf '🤖 %s\n' "$id"; fi
    ;;
  path)
    [[ $# -eq 1 ]] || usage
    ledger_path "$1"
    ;;
  add)
    at=$(date '+%Y-%m-%d %H:%M')
    if [[ "${1:-}" == --at ]]; then
      at=${2:-}
      shift 2 || usage
      if [[ "$at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]+)?)?(Z|[+-][0-9]{2}:?[0-9]{2})$ ]]; then
        # An ISO time with a zone → US Eastern.
        at=$(AT="$at" perl -MTime::Local=timegm -MPOSIX=strftime -e '
          my ($y,$mo,$d,$h,$mi,$s,$z) = $ENV{AT} =~ /^(\d+)-(\d+)-(\d+)T(\d+):(\d+)(?::(\d+))?(?:\.\d+)?(Z|[+-]\d\d:?\d\d)$/;
          my $t = timegm($s // 0, $mi, $h, $d, $mo - 1, $y);
          if ($z ne "Z") { my ($sg,$zh,$zm) = $z =~ /([+-])(\d\d):?(\d\d)/; $t -= ($sg eq "-" ? -1 : 1) * ($zh * 3600 + $zm * 60); }
          print strftime("%Y-%m-%d %H:%M", localtime $t);')
      fi
      [[ "$at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}$ ]] || die '--at takes "YYYY-MM-DD HH:MM" (US Eastern) or an ISO time with a zone'
    fi
    [[ $# -eq 4 ]] || usage
    note=$1 kind=$2 who=$3 call=$4
    case "$kind" in
      flag) box=f; whos='🤖' ;;
      routine) box=i; whos='🤖' ;;
      person) box='"'; whos='👤 👥' ;;
      scope-up) box=u; whos='👤 👥' ;;
      scope-down) box=d; whos='👤 👥' ;;
      *) die "kind is flag, routine, person, scope-up or scope-down" ;;
    esac
    ok=0
    for w in $whos; do [[ "$who" == "$w "* ]] && ok=1; done
    (( ok )) || die "a $kind call's who starts with one of: $whos"
    [[ -n "$call" ]] || usage
    [[ "$who$call" != *$'\n'* ]] || die "one line per call"
    (( $(printf '%s' "$call" | perl -CS -ne 'print length') <= 250 )) \
      || die "the call is over 250 characters. Write the decision up in its own note (decision-ledger skill) and record a short line linking it."
    ledger=$(ledger_path "$note")
    line="- [$box] $at · $who · $call"
    # Insert before the first ledger line made later than this one, so the ledger stays in
    # decision order even when a call is recorded late.
    grep -q '^## 🧭 Ledger' "$ledger" || printf '\n## 🧭 Ledger\n' >>"$ledger"
    LINE="$line" AT="$at" perl -0777 -i -pe '
      my ($line, $at) = ($ENV{LINE}, $ENV{AT});
      my ($head, $body) = /\A(.*?^## 🧭 Ledger[^\n]*\n?)(.*)\z/ms;
      my ($out, $done) = ("", 0);
      for my $l (split /^/m, $body) {
        if (!$done && $l =~ /^- \[.\] (\d{4}-\d\d-\d\d \d\d:\d\d) ·/ && $1 gt $at) {
          $out .= "$line\n"; $done = 1;
        }
        $out .= $l;
      }
      unless ($done) {
        $out .= "\n" if length($out) && $out !~ /\n\z/;
        $out .= "$line\n";
      }
      $head .= "\n" unless $head =~ /\n\z/;
      $_ = $head . $out;
    ' "$ledger"
    printf '%s\n%s\n' "$ledger" "$line"
    ;;
  *) usage ;;
esac
