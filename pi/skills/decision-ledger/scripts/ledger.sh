#!/usr/bin/env bash
# ledger.sh — find, create, and append to a project's decision ledger in the Obsidian vault.
#
# Usage:
#   ledger.sh path <project>
#       print the ledger's path, creating the note if missing
#   ledger.sh add [--at <time>] <project> <kind> <who> <call>
#       record one decision in decision order; print the ledger path and the line
#   ledger.sh whoami --model <model> [--role <role>] [--harness <name>] [--session <id>]
#       print this agent's <who>: "🤖 <role> (<harness> <model> · <session> · <machine>/<terminal>)"
#
# <project>  the project's note (absolute, or relative to the vault), the ledger note itself,
#            or, for work with no project note, --name "<name>": the Herdr workstream, else the
#            repo and branch
# <kind>     an agent's call: flag | routine     a person's call: person | scope-up | scope-down
# <who>      an agent: what `whoami` prints;  Saje: "👤 Saje via <source>";  anyone else: "👥 <name> via <source>"
# <call>     "[<flag class>] <what was decided, and why> (<link>)", 250 characters at most
#            (two lines in Obsidian); a decision that needs more gets its own note, linked
# --at       when the call was made, if not now (a relayed or backfilled call): "YYYY-MM-DD HH:MM"
#            in US Eastern, or an ISO time with a zone (a status line's 2026-12-10T14:12:00Z)
#
# Each kind is an Obsidian checkbox whose status the vault's Tasks plugin marks NON_TASK, so no
# task query picks it up: [f] open flag, [w] flag Saje kept, [c] flag Saje changed, [i] routine,
# ["] a person's call, [u] scope added, [d] scope cut. Times are US Eastern on every machine
# (DECISION_LEDGER_TZ overrides). A ledger for a Datadog project note (under Datadog/Projects/) or
# for a --name goes in Datadog/Projects/Project Details/, which the project's Project Details table
# lists; one for any other note goes alongside it. A new ledger is made from the vault template
# Extras/Templates/🌳 Decision Ledger.md. Writers on one machine take turns through a lock; writers
# on different machines meet in vault-ws-sync.sh (see ../SKILL.md). DECISION_LEDGER_VAULT
# overrides the vault (for tests).
set -euo pipefail

VAULT="${DECISION_LEDGER_VAULT:-$HOME/Obsidian/Tech-2}"
export TZ="${DECISION_LEDGER_TZ:-America/New_York}"
DETAILS="$VAULT/Datadog/Projects/Project Details"

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0" >&2; exit 2; }
die() { echo "ledger.sh: $*" >&2; exit 2; }

# resolve <project args...> → sets LEDGER (path), PROJECT (note name, or empty), TITLE
resolve() {
  if [[ "$1" == --name ]]; then
    [[ -n "${2:-}" ]] || die "--name needs a name"
    # Obsidian file names can't hold : * " \ / < > | ? # ^ [ ]: "Pooling: Ddog" → "Pooling - Ddog".
    PROJECT='' dir=$DETAILS
    TITLE=$(printf '%s' "$2" | perl -pe 's/\s*:\s*/ - /g; s{[*"\\/<>|?#^\[\]]}{-}g; s/\s+/ /g; s/^\s+|\s+$//g')
  else
    local note=$1
    [[ "$note" == /* ]] || note="$VAULT/$note"
    [[ -f "$note" ]] || { echo "ledger.sh: no project note at $note" >&2; exit 1; }
    if [[ "$(basename "$note")" == "🌳 "*" - Decision Ledger.md" ]]; then
      # Given the ledger itself (the path a board's Ledger: line holds): use it as it is.
      LEDGER=$note PROJECT=''
      TITLE=$(basename "$note" " - Decision Ledger.md"); TITLE=${TITLE#🌳 }
      return
    fi
    PROJECT=$(basename "$note" .md)
    dir=$(dirname "$note")
    [[ "$dir" == "$VAULT/Datadog/Projects" ]] && dir=$DETAILS
    # Drop the leading emoji and spaces: "📽️ CAVM AWS Org Account Transfer" → "CAVM AWS Org Account Transfer".
    TITLE=$(printf '%s' "$PROJECT" | perl -CS -pe 's/^[^\p{L}\p{N}]+//')
  fi
  LEDGER="$dir/🌳 $TITLE - Decision Ledger.md"
}

# write [<line> <at>]: create LEDGER from the template when it's missing, then insert <line>
# before the first ledger line made later than <at>, so the ledger stays in decision order even
# when a call is recorded late. One perl process does it all under an exclusive flock on a lock
# file for this ledger; the kernel drops the lock when the process ends, so a killed writer
# can't leave it stuck. Each write goes to a temp file renamed over the ledger.
write() {
  local locks="${TMPDIR:-/tmp}/decision-ledger-flocks"
  mkdir -p "$locks" "$(dirname "$LEDGER")"
  LOCKFILE="$locks/$(printf '%s' "$LEDGER" | cksum | cut -d' ' -f1).lock" LEDGER="$LEDGER" \
  TEMPLATE="$VAULT/Extras/Templates/🌳 Decision Ledger.md" NAME="🌳 $TITLE - Decision Ledger" \
  PROJECT="$PROJECT" CREATED="$(date '+%Y-%m-%d %H:%M:%S')" LINE="${1:-}" AT="${2:-}" \
  perl -MFcntl=:flock -e '
    sub slurp { open my $f, "<", $_[0] or die "ledger.sh: cannot read $_[0]: $!\n"; local $/; <$f> }
    sub spew { open my $f, ">", "$_[0].new" or die "ledger.sh: cannot write $_[0]: $!\n"; print $f $_[1]; close $f or die; rename "$_[0].new", $_[0] or die "ledger.sh: cannot replace $_[0]: $!\n" }
    open my $lock, ">>", $ENV{LOCKFILE} or die "ledger.sh: cannot open lock $ENV{LOCKFILE}: $!\n";
    flock $lock, LOCK_EX or die "ledger.sh: cannot lock $ENV{LOCKFILE}: $!\n";
    my $ledger = $ENV{LEDGER};
    unless (-e $ledger) {
      -e $ENV{TEMPLATE} or die "ledger.sh: the ledger template is missing: $ENV{TEMPLATE}\n";
      # Fill the template the way Templater would for a note made by hand.
      (my $p = $ENV{PROJECT}) =~ s/(["\\])/\\$1/g;
      my $t = slurp($ENV{TEMPLATE});
      $t =~ s/<% tp\.file\.title %>/$ENV{NAME}/g;
      $t =~ s/<% tp\.file\.creation_date\("YYYY-MM-DD HH:mm:ss"\) %>/$ENV{CREATED}/g;
      $t =~ s/^project:[ \t]*$/project: "[[$p]]"/m if length $p;
      spew($ledger, $t);
    }
    exit 0 unless length $ENV{LINE};
    my $doc = slurp($ledger);
    $doc .= ($doc =~ /\n\z/ ? "" : "\n") . "\n## 🧭 Ledger\n" unless $doc =~ /^## 🧭 Ledger/m;
    my ($head, $body) = $doc =~ /\A(.*?^## 🧭 Ledger[^\n]*\n?)(.*)\z/ms;
    $head .= "\n" unless $head =~ /\n\z/;
    my ($out, $done) = ("", 0);
    for my $l (split /^/m, $body) {
      if (!$done && $l =~ /^- \[.\] (\d{4}-\d\d-\d\d \d\d:\d\d) ·/ && $1 gt $ENV{AT}) {
        $out .= "$ENV{LINE}\n"; $done = 1;
      }
      $out .= $l;
    }
    unless ($done) {
      $out .= "\n" if length($out) && $out !~ /\n\z/;
      $out .= "$ENV{LINE}\n";
    }
    spew($ledger, $head . $out);
  '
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
    if [[ "${1:-}" == --name ]]; then [[ $# -eq 2 ]] || usage; else [[ $# -eq 1 ]] || usage; fi
    resolve "$@"
    write
    printf '%s\n' "$LEDGER"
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
    if [[ "${1:-}" == --name ]]; then
      [[ $# -eq 5 ]] || usage
      resolve "$1" "$2"; shift 2
    else
      [[ $# -eq 4 ]] || usage
      resolve "$1"; shift
    fi
    kind=$1 who=$2 call=$3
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
    line="- [$box] $at · $who · $call"
    write "$line" "$at"
    printf '%s\n%s\n' "$LEDGER" "$line"
    ;;
  *) usage ;;
esac
