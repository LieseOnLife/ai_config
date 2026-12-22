#!/usr/bin/env bash
# ledger.sh — find, create, and append to a project's decision ledger in the Obsidian vault, and
# read the flags Saje answered in it.
#
# Usage:
#   ledger.sh path <project>
#       print the ledger's path, creating the note if missing
#   ledger.sh add [--at <time>] [--details <text>] <project> <kind> <who> <call>
#       record one decision in decision order; print the ledger path and the summary line
#   ledger.sh whoami --model <model> [--role <role>] [--harness <name>] [--session <id>]
#       print this agent's <who>: "🤖 <role> (<harness> <model> · <session> · <machine>/<terminal>)"
#   ledger.sh answers <project> [--who <name>] [--quiet <s>]
#       print the flags Saje answered that you haven't handled: "<id> [w|c] <line>", then her
#       indented answer lines. Skips flags she marked 🤔 (hold) and a [c] with no answer yet.
#       Exits 3, printing none, when the note isn't quiet yet (see wait): she may still be typing.
#   ledger.sh handled <project> [--who <name>] <id>...
#       mark answers as acted on, so `answers` and `wait` skip them
#   ledger.sh wait <project> [--who <name>] [--every <s>] [--quiet <s>]
#       check the note's modified time every 60 s; once it holds an unhandled answer and has been
#       unchanged for 120 s (she's done typing), print `answers` and exit 0. Costs no tokens.
#       A workspace counts the 120 s up to the start of the last vault sync pass, not to now: her
#       later edits, or a 🤔, may still be on the laptop.
#   ledger.sh answer [--at <time>] <project> <id> keep|change <via> [<answer>]
#       record an answer she gave somewhere else (chat, whats-up) under its flag
#
# <project>  the project's note (absolute, or relative to the vault), the ledger note itself,
#            or, for work with no project note, --name "<name>": the Herdr workstream, else the
#            repo and branch
# <kind>     an agent's call: flag | routine     a person's call: person | scope-up | scope-down
# <who>      an agent: what `whoami` prints;  Saje: "👤 Saje via <source>";  anyone else: "👥 <name> via <source>"
# <call>     "[<flag class>] <what was decided, and why> (<link>)". Links in parentheses move to
#            the details entry; the rest is the summary text, 250 characters at most. A decision
#            that needs more gets its own note, linked.
# --details  where it was decided and why, for the details entry: a convo link, the reasoning
# --at       when the call was made, if not now (a relayed or backfilled call): "YYYY-MM-DD HH:MM"
#            in US Eastern, or an ISO time with a zone (a status line's 2026-12-10T14:12:00Z)
# --who      the flag's author as the summary shows it ("🤖 pr3.6"); without it, every flag. Use
#            the same --who, or none, for answers, handled and wait: each keeps its own handled list
#
# A ledger has a summary, `## 🧭 Decisions`, one line per decision in decision order:
#   - [f] 🤖 pr3.6: ❓ should D9 also check … [[#^d022|›]]
# and `## 🔎 Details`, the entry › jumps to, under a day heading:
#   ### 2026-12-08 Tue
#   - 09:02 · 🤖 pr3.6 (omp claude-opus-5-5 · 7fb001a5b8ad · ws/t17) · [#221318](…) ^d022
# Each box is an Obsidian checkbox whose status the vault's Tasks plugin marks NON_TASK, so no
# task query picks it up: [f] open flag, [w] flag Saje kept, [c] flag Saje changed (her answer on
# indented lines under it), [i] routine, ["] a person's call, [u] scope added, [d] scope cut.
# Times are US Eastern on every machine (DECISION_LEDGER_TZ overrides). A ledger for a Datadog
# project note (under Datadog/Projects/) or for a --name goes in Datadog/Projects/Project Details/,
# which the project's Project Details table lists; one for any other note goes alongside it. A new
# ledger is made from the vault template Extras/Templates/🌳 Decision Ledger.md. Writers on one
# machine take turns through a lock; writers on different machines meet in vault-ws-sync.sh (see
# ../SKILL.md). DECISION_LEDGER_VAULT and DECISION_LEDGER_STATE override the vault and the
# handled-answers folder (for tests).
set -euo pipefail

VAULT="${DECISION_LEDGER_VAULT:-$HOME/Obsidian/Tech-2}"
STATE="${DECISION_LEDGER_STATE:-$HOME/.local/state/decision-ledger}"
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
    if [[ "$(basename "$note")" == "🌳 "*" - Decision Ledger.md" ]]; then
      # Given the ledger itself (the path a board's Ledger: line holds): use it as it is.
      LEDGER=$note PROJECT=''
      TITLE=$(basename "$note" " - Decision Ledger.md"); TITLE=${TITLE#🌳 }
      return
    fi
    [[ -f "$note" ]] || { echo "ledger.sh: no project note at $note" >&2; exit 1; }
    PROJECT=$(basename "$note" .md)
    dir=$(dirname "$note")
    [[ "$dir" == "$VAULT/Datadog/Projects" ]] && dir=$DETAILS
    # Drop the leading emoji, spaces and quotes: "📽️ CAVM AWS Org Account Transfer" → "CAVM AWS Org Account Transfer".
    # Then clean the rest the way --name does: '🎞️ "Testing" Account Type' → 'Testing Account Type'.
    TITLE=$(printf '%s' "$PROJECT" | perl -CS -pe 's/^[^\p{L}\p{N}]+//; s/"//g; s/\s*:\s*/ - /g; s{[*\\\/<>|?#^\[\]]}{-}g; s/\s+/ /g; s/^\s+|\s+$//g')
  fi
  LEDGER="$dir/🌳 $TITLE - Decision Ledger.md"
}

# take_project "$@" → resolves the project from the front of the args; sets NPROJ to how many it used
take_project() {
  [[ $# -gt 0 ]] || usage
  if [[ "$1" == --name ]]; then resolve "$1" "${2:-}"; NPROJ=2; else resolve "$1"; NPROJ=1; fi
}

# eastern <time> → "YYYY-MM-DD HH:MM" in US Eastern, from that form or an ISO time with a zone
eastern() {
  local at=$1
  if [[ "$at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]+)?)?(Z|[+-][0-9]{2}:?[0-9]{2})$ ]]; then
    at=$(AT="$at" perl -MTime::Local=timegm -MPOSIX=strftime -e '
      my ($y,$mo,$d,$h,$mi,$s,$z) = $ENV{AT} =~ /^(\d+)-(\d+)-(\d+)T(\d+):(\d+)(?::(\d+))?(?:\.\d+)?(Z|[+-]\d\d:?\d\d)$/;
      my $t = timegm($s // 0, $mi, $h, $d, $mo - 1, $y);
      if ($z ne "Z") { my ($sg,$zh,$zm) = $z =~ /([+-])(\d\d):?(\d\d)/; $t -= ($sg eq "-" ? -1 : 1) * ($zh * 3600 + $zm * 60); }
      print strftime("%Y-%m-%d %H:%M", localtime $t);')
  fi
  [[ "$at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}$ ]] || die '--at takes "YYYY-MM-DD HH:MM" (US Eastern) or an ISO time with a zone'
  printf '%s' "$at"
}

chars() { local n; n=$(printf '%s' "$1" | perl -CS -0777 -ne 'print length'); printf '%s' "${n:-0}"; }

# write <op>: under an exclusive flock on this ledger's lock file, create LEDGER from the template
# when it's missing, then run <op> (add | answer) on it. One perl process does it all; the kernel
# drops the lock when the process ends, so a killed writer can't leave it stuck. Each write goes to
# a temp file renamed over the ledger. In a workspace's copy of the vault each write waits for a new
# second, because the vault sync compares times to the second and the laptop wins a tie.
#   add:    insert the summary line before the first decision made later than AT, and its details
#           entry at AT's place under AT's day heading. Ids are d001, d002, … in recording order.
#   answer: set ID's box to BOX and add ANSWER as an indented line under it.
write() {
  local locks="${TMPDIR:-/tmp}/decision-ledger-flocks"
  mkdir -p "$locks" "$(dirname "$LEDGER")"
  OP="$1" LOCKFILE="$locks/$(printf '%s' "$LEDGER" | cksum | cut -d' ' -f1).lock" LEDGER="$LEDGER" \
  TEMPLATE="$VAULT/Extras/Templates/🌳 Decision Ledger.md" NAME="🌳 $TITLE - Decision Ledger" \
  PROJECT="$PROJECT" CREATED="$(date '+%Y-%m-%d %H:%M:%S')" SYNCED="$VAULT/.synced-at" \
  perl -MFcntl=:flock -MTime::Local=timegm -e '
    sub slurp { open my $f, "<", $_[0] or die "ledger.sh: cannot read $_[0]: $!\n"; local $/; <$f> }
    sub spew { if (-e $ENV{SYNCED} && -e $_[0]) { select undef, undef, undef, 0.05 while (stat $_[0])[9] == time } open my $f, ">", "$_[0].new" or die "ledger.sh: cannot write $_[0]: $!\n"; print $f $_[1]; close $f or die; rename "$_[0].new", $_[0] or die "ledger.sh: cannot replace $_[0]: $!\n" }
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
    exit 0 if $ENV{OP} eq "path";
    my $doc = slurp($ledger);
    my ($head, $sum, $mid, $det) = $doc =~ /\A(.*?^## 🧭 Decisions[^\n]*\n)(.*?)(^## 🔎 Details[^\n]*\n)(.*)\z/ms
      or die "ledger.sh: $ledger has no ## 🧭 Decisions and ## 🔎 Details sections (an old layout?)\n";
    my @sum = split /^/m, $sum;
    $_ .= "\n" for grep { !/\n\z/ } @sum;

    if ($ENV{OP} eq "answer") {
      my ($i) = grep { $sum[$_] =~ /^- \[f\] .*\[\[#\^\Q$ENV{ID}\E\|›\]\]\s*$/ } 0..$#sum;
      defined $i or die "ledger.sh: no open flag $ENV{ID} in $ledger\n";
      $sum[$i] =~ s/^- \[f\]/- [$ENV{BOX}]/;
      my $j = $i + 1; $j++ while $j <= $#sum && $sum[$j] =~ /^(\t|  )\s*\S/;
      splice @sum, $j, 0, "\t- $ENV{ANSWER}\n";
      spew($ledger, $head . join("", @sum) . $mid . $det);
      exit 0;
    }

    # add: when each decision was made, from the details entries
    my %when; my ($day, $max) = ("", 0);
    for (split /^/m, $det) {
      $day = $1 if /^### (\d{4}-\d\d-\d\d)/;
      if (/^- (\d\d:\d\d) · .* \^d(\d+)\s*$/) { $when{$2 + 0} = "$day $1"; $max = $2 if $2 > $max }
    }
    for (@sum) { $max = $1 if /\[\[#\^d(\d+)\|›\]\]\s*$/ && $1 > $max }
    my $id = sprintf "d%03d", $max + 1;
    my ($at, $d, $t) = ($ENV{AT}, split / /, $ENV{AT});

    # summary: before the first decision made later; its indented answer lines stay with it
    my $line = "- [$ENV{BOX}] $ENV{SHORT}: $ENV{CALL} [[#^$id|›]]\n";
    my ($k) = grep { $sum[$_] =~ /^- \[.\] .*\[\[#\^d(\d+)\|›\]\]\s*$/ && exists $when{$1 + 0} && $when{$1 + 0} gt $at } 0..$#sum;
    unless (defined $k) { $k = @sum; $k-- while $k > 0 && $sum[$k - 1] =~ /^\s*$/ }
    splice @sum, $k, 0, $line;
    push @sum, "\n" unless $sum[-1] =~ /^\s*$/;

    # details: under the day heading, in time order; a new day heading goes in date order
    my @dl = split /^/m, $det;
    $_ .= "\n" for grep { !/\n\z/ } @dl;
    my $entry = "- $t · $ENV{WHO}" . join("", map { length $_ ? " · $_" : "" } $ENV{LINKS}, $ENV{DETAILS}) . " ^$id\n";
    my ($hi) = grep { $dl[$_] =~ /^### \Q$d\E\b/ } 0..$#dl;
    if (defined $hi) {
      my $j = $hi + 1; my $pos;
      while ($j <= $#dl && $dl[$j] !~ /^#/) {
        if ($dl[$j] =~ /^- (\d\d:\d\d) · / && $1 gt $t) { $pos = $j; last }
        $pos = $j + 1 if $dl[$j] =~ /^- /;
        $j++;
      }
      splice @dl, $pos // $hi + 1, 0, $entry;
    } else {
      my ($y, $mo, $dd) = split /-/, $d;
      my $wd = (qw(Sun Mon Tue Wed Thu Fri Sat))[(gmtime timegm(0, 0, 12, $dd, $mo - 1, $y))[6]];
      my ($ni) = grep { $dl[$_] =~ /^### (\d{4}-\d\d-\d\d)/ && $1 gt $d } 0..$#dl;
      my @block = ("### $d $wd\n", $entry, "\n");
      if (defined $ni) { splice @dl, $ni, 0, @block }
      else { push @dl, "\n" if @dl && $dl[-1] !~ /^\s*$/; push @dl, @block }
    }
    spew($ledger, $head . join("", @sum) . $mid . join("", @dl));
    print $line;
  '
}

# answered <ledger> <who> → "<id> [w|c] <summary line>" and its indented answer lines, for each
# flag Saje answered: [w], or [c] with an answer line; none holding 🤔; skipping handled ids.
answered() {
  [[ -f "$1" ]] || return 0
  LEDGER="$1" WHO="$2" SEEN="$3" perl -e '
    my %seen;
    if (open my $s, "<", $ENV{SEEN}) { chomp, $seen{$_} = 1 for <$s> }
    open my $f, "<", $ENV{LEDGER} or exit 0;
    my ($in, @items) = (0);
    while (<$f>) {
      if (/^## /) { $in = /^## 🧭 Decisions/; next }
      next unless $in;
      if (/^- \[(.)\] /) { push @items, { box => $1, line => $_, kids => [], text => 0 }; next }
      next unless @items && /^\s+(\S[^\r\n]*)/;
      my $said = $1;
      push @{ $items[-1]{kids} }, $_;
      # Only list markers, a checkbox or a divider (---): an answer still to be typed.
      next if $said =~ /^(?:(?:[-*+]|\d+[.)])(?:\s+|$))*(?:\[.\]\s*)?(?:([-*_])(?:\s*\g1){2,}\s*)?$/;
      $items[-1]{text} = 1;
    }
    for my $it (@items) {
      next unless $it->{box} =~ /^[wc]$/;
      my ($id) = $it->{line} =~ /\[\[#\^(d\d+)\|›\]\]\s*$/ or next;
      next if $seen{$id};
      next if length $ENV{WHO} && $it->{line} !~ /^- \[.\] \Q$ENV{WHO}\E: /;
      next if $it->{box} eq "c" && !$it->{text};
      next if grep { /🤔/ } $it->{line}, @{ $it->{kids} };
      print "$id $it->{line}", @{ $it->{kids} };
    }'
}

seen_file() {  # <ledger> <who> → the file that lists the ids this who has handled
  printf '%s/%s.%s.seen' "$STATE" "$(printf '%s' "$1" | cksum | cut -d' ' -f1)" "$(printf '%s' "${2:-all}" | cksum | cut -d' ' -f1)"
}

# opt_who "$@" → WHO from a --who <name> at the front; sets NWHO to how many args it used
opt_who() { WHO='' NWHO=0; if [[ "${1:-}" == --who ]]; then WHO=${2:-}; [[ -n "$WHO" ]] || die "--who needs a name"; NWHO=2; fi; }

# changed <file> → "<modified time> <size> <inode> <status time>", times to the nanosecond: two
# edits in one second still differ, and so does a replaced file that kept its modified time
changed() { perl -MTime::HiRes=stat -e 'my @s = stat shift; printf "%.9f %d %d %.9f", @s ? @s[9, 7, 1, 10] : (0) x 4' "$1"; }

QUIET=120  # seconds a note must be unchanged before its answers count (see wait in the usage)

# settled <what changed printed> <seconds> → true when that change is at least that old, as of now or,
# in a workspace's copy of the vault, as of the pass vault-ws-sync.sh last recorded there
settled() {
  local now
  if [[ -e "$VAULT/.synced-at" ]]; then
    now=$(cat "$VAULT/.synced-at" 2>/dev/null)
    # Damaged, or from the future: wait for the next pass to write it again.
    [[ "$now" =~ ^[0-9]{1,11}$ ]] && (( 10#$now <= $(date +%s) )) || return 1
  else
    now=$(date +%s)
  fi
  (( 10#$now - ${1%%[. ]*} >= 10#$2 ))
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
    # Short forms keep the details entry short: the model without its gateway path, and the session
    # ID's last 12 characters, its random part (UUIDv7 IDs share their time prefix), which
    # `fd <them> ~/.omp/agent/sessions` finds.
    (( ${#session} > 12 )) && session=${session: -12}
    printf '🤖 %s (%s)\n' "${role:-agent}" "$harness ${model##*/} · $session · $machine/${HC_TERMINAL_ID:-no-terminal}"
    ;;
  path)
    if [[ "${1:-}" == --name ]]; then [[ $# -eq 2 ]] || usage; else [[ $# -eq 1 ]] || usage; fi
    resolve "$@"
    write path
    printf '%s\n' "$LEDGER"
    ;;
  add)
    at=$(date '+%Y-%m-%d %H:%M') details=''
    while [[ "${1:-}" == --at || "${1:-}" == --details ]]; do
      [[ $# -ge 2 ]] || usage
      if [[ "$1" == --at ]]; then at=$(eastern "$2"); else details=$2; fi
      shift 2
    done
    take_project "$@"; shift "$NPROJ"
    [[ $# -eq 3 ]] || usage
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
    [[ "$who$call$details" != *$'\n'* ]] || die "one line per call"
    # The summary names who by emoji and name; the rest of who (model, session, source) goes to
    # the details entry, and so do the call's parenthesized links: "(#221670)", "([a](x), [b](y))".
    short=$(printf '%s' "$who" | perl -CSDA -ne '/^(\S+ \S+)/ and print $1')
    # A link is [[a note]] or [text](target "title"); a target may be <bracketed>, hold escapes,
    # or nest balanced parentheses. The trailing "." keeps an empty call from being swallowed.
    split=$(printf '%s' "$call" | perl -CS -0777 -ne '
      my $group = qr{
        \s*\( ( (?&lk) (?: ,\s* (?&lk) )* ) \)
        (?(DEFINE)
          (?<lk> \[\[ [^\]]+ \]\] | \[ (?: \\. | [^\]\\] )* \] \( \s* (?&dest) (?: \s+ (?: "[^"]*" | \x27[^\x27]*\x27 ) )? \s* \) )
          (?<dest> (?> <[^>\n]*> | (?: \\. | [^()\\\s] | \( (?&dest) \) )*+ ) )
        )
      }x;
      my @l; s/$group/push @l, $1; ""/ge; s/\s+$//;
      print join(", ", @l), "\n", $_, "."')
    split=${split%.} links=${split%%$'\n'*} call=${split#*$'\n'}
    [[ -n "$call" ]] || die "the call needs words besides its links: say what was decided"
    (( $(chars "$call") <= 250 )) \
      || die "the call is over 250 characters. Write the decision up in its own note (decision-ledger skill) and record a short line linking it."
    (( $(chars "$details") <= 250 )) \
      || die "--details is over 250 characters. Write the decision up in its own note (decision-ledger skill) and link it."
    line=$(BOX=$box SHORT=$short CALL=$call WHO=$who LINKS=$links DETAILS=$details AT=$at write add)
    printf '%s\n%s\n' "$LEDGER" "$line"
    ;;
  answer)
    at=$(date '+%Y-%m-%d %H:%M')
    if [[ "${1:-}" == --at ]]; then [[ $# -ge 2 ]] || usage; at=$(eastern "$2"); shift 2; fi
    take_project "$@"; shift "$NPROJ"
    [[ $# -eq 3 || $# -eq 4 ]] || usage
    id=$1 how=$2 via=$3 text=${4:-}
    [[ "$id" =~ ^d[0-9]+$ ]] || die "the id looks like d042: what follows ^ in the flag's › link"
    case "$how" in keep) box=w; text=${text:-kept} ;; change) box=c; [[ -n "$text" ]] || die "a change needs her answer" ;; *) usage ;; esac
    [[ "$via$text" != *$'\n'* ]] || die "one line per answer"
    BOX=$box ID=$id ANSWER="$text · 👤 Saje via $via, $at" write answer
    printf '%s\n' "$LEDGER"
    ;;
  answers)
    take_project "$@"; shift "$NPROJ"
    opt_who "$@"; shift "$NWHO"
    quiet=$QUIET
    if [[ "${1:-}" == --quiet ]]; then quiet=${2:-}; shift 2 || usage; fi
    [[ $# -eq 0 ]] || usage
    [[ "$quiet" =~ ^[0-9]+$ ]] || die "--quiet takes whole seconds"
    c=$(changed "$LEDGER")
    out=$(answered "$LEDGER" "$WHO" "$(seen_file "$LEDGER" "$WHO")")
    [[ -n "$out" ]] || exit 0
    if ! settled "$c" "$quiet" || [[ "$(changed "$LEDGER")" != "$c" ]]; then
      echo "ledger.sh: the note has not been quiet for $quiet s yet, so Saje may still be typing. Run wait, or answers again later." >&2
      exit 3
    fi
    printf '%s\n' "$out"
    ;;
  handled)
    take_project "$@"; shift "$NPROJ"
    opt_who "$@"; shift "$NWHO"; [[ $# -gt 0 ]] || usage
    mkdir -p "$STATE"
    for id in "$@"; do [[ "$id" =~ ^d[0-9]+$ ]] || die "not an id: $id"; printf '%s\n' "$id"; done >>"$(seen_file "$LEDGER" "$WHO")"
    ;;
  wait)
    take_project "$@"; shift "$NPROJ"
    opt_who "$@"; shift "$NWHO"
    every=60 quiet=$QUIET
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --every) every=${2:-}; shift 2 || usage ;;
        --quiet) quiet=${2:-}; shift 2 || usage ;;
        *) usage ;;
      esac
    done
    [[ "$every" =~ ^[0-9]+$ && "$quiet" =~ ^[0-9]+$ ]] || die "--every and --quiet take whole seconds"
    seen=$(seen_file "$LEDGER" "$WHO") last='' out=''
    # Only a change to the note makes it read it; the quiet window lets her finish typing. Before
    # exiting it reads again, so an answer handled meanwhile (by a chat turn) isn't acted on twice,
    # and starts the window over if she edited the note during that read.
    while :; do
      c=$(changed "$LEDGER")
      if [[ "$c" != "$last" ]]; then out=$(answered "$LEDGER" "$WHO" "$seen"); last=$c; fi
      if [[ -n "$out" ]] && settled "$c" "$quiet"; then
        out=$(answered "$LEDGER" "$WHO" "$seen")
        if [[ -n "$out" && "$(changed "$LEDGER")" == "$c" ]]; then printf '%s\n' "$out"; exit 0; fi
      fi
      sleep "$every"
    done
    ;;
  *) usage ;;
esac
