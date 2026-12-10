#!/usr/bin/env bash
# context-before-after.sh [--from <UTC time>] <UTC switch time> <worktree dir name>...
# Compares swarm slices' main sessions before and after a context change (e.g. turning on
# notes-backed context windows), from the omp session files on this machine.
# Prints, for each side: slices active, model requests, average context per request
# (input + cache read + cache write tokens), cost, compactions, and new_context rollovers.
# --from drops records older than that time, so "before" covers only the last earlier setup.
# Example: context-before-after.sh --from 2026-12-10T15:05:00Z 2026-12-10T16:37:00Z aot-pr2-1 aot-pr3-3
set -euo pipefail

utc='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
from="1970-01-01T00:00:00Z"
if [[ "${1:-}" == --from ]]; then from=${2:-}; shift 2 || true; fi
(($# >= 2)) || { echo "usage: $0 [--from <UTC time>] <UTC switch time> <worktree dir name>..." >&2; exit 2; }
at=$1; shift
# Session timestamps are UTC with milliseconds; times are compared at whole seconds.
[[ "$at" =~ $utc && "$from" =~ $utc ]] || { echo "times are UTC, like 2026-12-10T16:37:00Z" >&2; exit 2; }
sessions=${OMP_SESSIONS_DIR:-$HOME/.omp/agent/sessions}

for dir in "$@"; do
  # The newest top-level session of the worktree is the slice; subagent files live one level down.
  f=$(ls -t "$sessions"/*"$dir"/*.jsonl 2>/dev/null | head -1 || true)
  [[ -n "$f" ]] || { echo "no session for $dir" >&2; continue; }
  jq -rc --arg at "$at" --arg from "$from" --arg dir "$dir" '
    (((.timestamp // "") | sub("\\.[0-9]+Z$"; "Z"))) as $t
    | select($t >= $from)
    | (if $t >= $at then "after" else "before" end) as $side
    | if .type == "message" and .message.role == "assistant" and .message.usage then
        {k: "req", ctx: ((.message.usage.input // 0) + (.message.usage.cacheRead // 0) + (.message.usage.cacheWrite // 0)),
         cost: (.message.usage.cost.total // 0),
         rollovers: ([.message.content[]? | select(.type == "toolCall" and .name == "new_context")] | length)}
      elif .type == "compaction" then {k: "compaction"}
      else empty end
    | . + {dir: $dir, side: $side}' "$f"
done | jq -rs '
  group_by(.side) | sort_by(.[0].side == "after")[]
  | (map(select(.k == "req"))) as $r
  | [ .[0].side,
      (map(.dir) | unique | length),
      ($r | length),
      (if ($r | length) > 0 then (($r | map(.ctx) | add) / ($r | length) / 1000 | floor | tostring) + "k" else "-" end),
      ("$" + (($r | map(.cost) | add // 0) * 100 | round / 100 | tostring)),
      (map(select(.k == "compaction")) | length),
      ($r | map(.rollovers) | add // 0) ]
  | @tsv' | { printf 'side\tslices\trequests\tavg_ctx\tcost\tcompactions\trollovers\n'; cat; } | column -t -s $'\t'
