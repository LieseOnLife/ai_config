#!/usr/bin/env bash
# remote-task.sh - run a result-returning omp subagent on one of Saje's Datadog Workspaces, from a
# laptop orchestrator in Herdr. The subagent is a Herdr child terminal of the caller (no pane), so
# hc types a note into the caller when it ends.
#
#   spawn   --slug <slug> --brief <file> --repo <repo dir on the workspace> --ref <commit>
#           [--write <new branch>] [--agent <name>] [--model <provider/model[:level]>]
#           [--input <laptop file>]... [--machines ws,ws2] [--cap 4]
#           Prints `id=<id> machine=<m> target=<m/tN> sha=<sha> worktree=<path>`.
#   status  <id>    running | done | failed: <why> | lost (its terminal ended before omp did)
#                   | unreachable (the workspace didn't answer; ask again later)
#   collect <id>    Prints the result (the subagent's final reply); copies its out/ files to
#                   ~/.local/state/remote-task/<id>/out/ on the laptop; removes the finished
#                   terminal. Exit 3 while running or unreachable, 5 when lost, 1 when failed or
#                   when a copy failed (the terminal is kept).
#   resume  <id>    Starts a lost or failed run again in its worktree; its `started` file makes it
#                   carry on.
#   rm      <id>    Ends the terminal if live; removes the worktree, the run folder and the laptop
#                   copy of out/ (pushed branches are kept). Keeps the record if cleanup failed.
#
# --ref must resolve on the workspace (push first): a commit SHA, or origin/<branch>. Each run gets
# its own worktree at that commit: detached for read-only work, on the new branch --write for work
# that commits.
# Exit 2: no workspace reachable and nothing launched; use the local task tool instead.
# Exit 4: every workspace is at the cap; wait, or use the local task tool.
set -uo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
pick="$here/../../split-agent/scripts/pick-workspace.sh"
reg="$HOME/.local/state/remote-task"
die() { echo "remote-task: $*" >&2; exit 1; }
name_ok() { [[ "$1" =~ ^[A-Za-z0-9._-]+$ && "$1" != .* ]]; }
branch_ok() { [[ "$1" =~ ^[A-Za-z0-9._/-]+$ && "$1" != -* && "$1" != *..* && "$1" != */ ]]; }

load() {
  name_ok "${1:-}" && [[ -f "$reg/$1.env" ]] || die "no run ${1:-}"
  # shellcheck source=/dev/null
  source "$reg/$1.env"
}
# The record is sourced later, so every value goes through %q and the file appears whole.
save() {
  { printf 'id=%q\nmachine=%q\ntarget=%q\nworktree=%q\nrun=%q\nomp=%q\nname=%q\n' \
      "$id" "$machine" "$target" "$worktree" "$run" "$omp" "$name"
    printf 'omp_args=('; printf '%q ' "${omp_args[@]}"; echo ')'
  } >"$reg/$id.env.tmp" && mv "$reg/$id.env.tmp" "$reg/$id.env"
}
# remote <timeout> <fixed sh code> [args...]: values reach the workspace as $1.., never as code.
remote() { local t=$1 code=$2; shift 2; hc exec --on "$machine" --timeout "$t" sh -c "$code" sh "$@" </dev/null; }
# shellcheck disable=SC2016 # expands on the workspace
exit_code() { remote 30 'cat "$1/exit" 2>/dev/null || true' "$run"; }

run_status() {
  local code term
  code=$(exit_code) || { echo unreachable; return; }
  if [[ -z "$code" ]]; then
    term=$(hc ls --all --json </dev/null | jq -r --arg a "$target" '.terminals[] | select(.address == $a) | .state') \
      || { echo unreachable; return; }
    [[ "$term" == live ]] && { echo running; return; }
    code=$(exit_code) || { echo unreachable; return; }  # it may have ended between the two reads
  fi
  case "$code" in
    0) echo "done" ;;
    [0-9]*) echo "failed: omp exited $code (hc read $target)" ;;
    *) echo lost ;;
  esac
}

# Runs omp in print mode, keeping its final reply in answer.md and its exit code in exit, so the
# result never depends on the subagent's tools (a read-only agent can't write files). The omp path
# and the @brief stay in argv, so agent-supervisor sees an agent started on a prompt and won't pause
# the workspace under it. --wait-async keeps omp alive for its own background jobs.
# shellcheck disable=SC2016 # expands in the workspace's bash
wrap='set -o pipefail; r=$1; shift; rm -f "$r/exit"; "$@" | tee "$r/answer.md"; s=$?; echo "$s" >"$r/exit"; exit "$s"'
start() {
  local out attempt missing i
  for attempt in 1 2; do
    out=$(hc run --on "$machine" --bg --name "$name" --cwd "$worktree" --label "remote-task=$id" --json \
      -- bash -c "$wrap" remote-task "$run" "$omp" -p --wait-async "${omp_args[@]}" "@$run/brief.md" </dev/null) || return 1
    target=$(jq -r '.address' <<<"$out")
    [[ "$target" == */* ]] || return 1
    # An agent's tool list can name tools this machine's settings turn off (find, ast_grep); omp
    # checks that before anything else and exits naming them. Drop those and start once more.
    [[ " ${omp_args[*]} " == *" --tools "* ]] || return 0
    sleep 8
    [[ "$(exit_code)" == 2 ]] || return 0
    missing=$(hc read "$target" --lines 20 </dev/null | sed -n 's/.*Built-in tools unavailable in this session: //p' | tr -d ' .' | tail -1)
    [[ -n "$missing" && "$attempt" == 1 ]] || return 0
    hc rm "$target" </dev/null >/dev/null 2>&1
    for i in "${!omp_args[@]}"; do
      [[ "${omp_args[$i]}" == --tools ]] || continue
      omp_args[i+1]=$(tr ',' '\n' <<<"${omp_args[i+1]}" | grep -vxF -f <(tr ',' '\n' <<<"$missing") | paste -sd, -)
    done
  done
}

# An agent's tools, from either frontmatter form: a `  - name` list or `tools: a, b` / `[a, b]`.
agent_tools() {
  awk '/^tools:/ { sub(/^tools:[ \t]*/, ""); gsub(/[][" \t]/, ""); if ($0 != "") { print; exit } t=1; next }
       t && /^[ \t]+- / { sub(/^[ \t]+- /, ""); gsub(/["\t ]/, ""); printf "%s%s", s, $0; s=","; next }
       t { exit }' <<<"$1"
}

cmd_spawn() {
  local slug="" brief="" repo="" ref="" write="" agent="" model="" machines="" cap=4 inputs=() rc
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --slug) slug="$2" ;; --brief) brief="$2" ;; --repo) repo="$2" ;; --ref) ref="$2" ;;
      --write) write="$2" ;; --agent) agent="$2" ;; --model) model="$2" ;;
      --input) inputs+=("$2") ;; --machines) machines="$2" ;; --cap) cap="$2" ;;
      *) die "unknown argument: $1" ;;
    esac
    shift 2
  done
  [[ "$slug" =~ ^[a-z0-9][a-z0-9-]{0,24}$ ]] || die "--slug: 1-25 of a-z 0-9 -"
  [[ -f "$brief" && -n "$repo" && -n "$ref" ]] || die "spawn needs --slug, --brief <file>, --repo, --ref"
  [[ -z "$agent" ]] || name_ok "$agent" || die "--agent: a plain agent name"
  [[ -z "$write" ]] || branch_ok "$write" || die "--write: not a branch name: $write"
  if [[ "$ref" =~ ^[0-9a-f]{7,40}$ ]]; then :
  elif [[ "$ref" == origin/* ]] && branch_ok "${ref#origin/}"; then :
  else die "--ref takes a commit SHA or origin/<branch> (push the branch first)"; fi
  for f in "${inputs[@]}"; do
    if ! [[ -f "$f" ]] || ! name_ok "$(basename "$f")"; then die "bad input file: $f"; fi
  done

  mkdir -p "$reg" && chmod 700 "$reg" && [[ -O "$reg" ]] || die "can't make a private $reg"
  for _ in 1 2 3 4 5; do
    id="$slug-$(date +%Y%m%d%H%M%S)-$(printf %04x $((RANDOM)))"
    mkdir "$reg/$id" 2>/dev/null && break
    id=""
  done
  [[ -n "$id" ]] || die "couldn't allocate a run id"
  name="rt-${id##*-}-$slug"; name=${name:0:32}

  machine=$("$pick" --reserve "$id" --cap "$cap" ${machines:+--machines "$machines"}); rc=$?
  (( rc == 0 )) || { rmdir "$reg/$id"; exit "$rc"; }
  trap '"$pick" --release "$id"; [[ -f "$reg/$id.env" ]] || rm -rf "${reg:?}/$id"' EXIT

  omp=$(hc exec --on "$machine" zsh -lc 'command -v omp' </dev/null 2>/dev/null)
  [[ "$omp" == /* ]] || die "omp isn't on PATH on $machine"
  # shellcheck disable=SC2016 # expands on the workspace
  repo=$(remote 60 'case $1 in "~/"*) set -- "$HOME/${1#"~/"}";; esac; cd "$1" 2>/dev/null && pwd -P' "$repo") \
    && [[ -n "$repo" ]] || die "repo not found on $machine"
  # Fetch just what the run needs: a full fetch of a stale big clone can take many minutes.
  if [[ "$ref" == origin/* ]]; then
    # shellcheck disable=SC2016
    remote 600 'git -C "$1" fetch -q origin "+refs/heads/$2:refs/remotes/origin/$2"' "$repo" "${ref#origin/}"
  else
    # shellcheck disable=SC2016
    remote 600 'git -C "$1" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$1" fetch -q origin "$2"' "$repo" "$ref"
  fi || die "couldn't fetch $ref on $machine"
  # shellcheck disable=SC2016
  sha=$(remote 60 'git -C "$1" rev-parse --verify --quiet "$2^{commit}"' "$repo" "$ref") || die "$ref doesn't resolve on $machine"
  # shellcheck disable=SC2016
  run="$(remote 60 'printf %s "$HOME"')/.local/state/remote-task/$id"
  worktree="$(dirname "$repo")/$(basename "$repo")-worktrees/rt-$id"
  if [[ -n "$write" ]]; then
    # shellcheck disable=SC2016
    remote 300 'git -C "$1" worktree add -q -b "$2" "$3" "$4"' "$repo" "$write" "$worktree" "$sha" || die "couldn't make worktree on branch $write"
  else
    # shellcheck disable=SC2016
    remote 300 'git -C "$1" worktree add -q --detach "$2" "$3"' "$repo" "$worktree" "$sha" || die "couldn't make worktree at $sha"
  fi
  # shellcheck disable=SC2016
  remote 60 'mkdir -p "$(dirname "$1")" && mkdir -m 700 "$1" && mkdir "$1/inputs" "$1/out"' "$run" || die "couldn't make a fresh $run"
  for f in "${inputs[@]}"; do
    # shellcheck disable=SC2094 # reads the laptop file, writes the workspace copy
    hc file write --on "$machine" "$run/inputs/$(basename "$f")" <"$f" >/dev/null || die "couldn't copy $f"
  done

  omp_args=()
  local def front tools level config model_note=""
  if [[ -n "$agent" ]]; then
    # The agent's definition: Saje's own, else omp's bundled ones (unpacked once per machine).
    # shellcheck disable=SC2016
    def=$(remote 120 'f=$HOME/.omp/agent/agents/$1.md; [ -f "$f" ] || { d=$HOME/.local/state/remote-task/agents; [ -d "$d" ] || "$2" agents unpack --dir "$d" >/dev/null 2>&1; f=$d/$1.md; }; cat "$f"' "$agent" "$omp") \
      || die "no agent named $agent on $machine"
    front=$(awk 'NR==1 && /^---$/ {f=1; next} f && /^---$/ {exit} f' <<<"$def")
    awk 'NR==1 && /^---$/ {f=1; next} f && /^---$/ {f=0; b=1; next} b' <<<"$def" \
      | hc file write --on "$machine" "$run/agent.md" >/dev/null || die "couldn't write the agent prompt"
    omp_args+=(--append-system-prompt "$run/agent.md")
    tools=$(agent_tools "$front")
    [[ -n "$tools" ]] && omp_args+=(--tools "$tools")
    if [[ -z "$model" ]]; then
      # Same precedence as the local task tool: task.agentModelOverrides, then the agent's own model.
      # shellcheck disable=SC2016
      config=$(remote 30 'cat "$HOME/.omp/agent/config.yml" 2>/dev/null || true')
      model=$(awk -v a="$agent" '/^  agentModelOverrides:/ {o=1; next} o && /^    [^ ]/ { k=$1; sub(/:$/, "", k); if (k == a) { print $2; exit } next } o {o=0}' <<<"$config")
      [[ -n "$model" ]] || model=$(awk '/^model: [^@-]/ {sub(/^model: /, ""); print; exit}' <<<"$front")
      level=$(awk '/^thinking(Level)?: / {sub(/^thinking(Level)?: /, ""); print; exit}' <<<"$front")
      [[ -n "$model" && -n "$level" && "$model" != *:* && "$level" != auto ]] && model="$model:$level"
    fi
  fi
  if [[ -n "$model" ]]; then
    # A model the machine's omp doesn't have would end the run at once; use its default instead.
    # shellcheck disable=SC2016
    if remote 120 '"$1" models --json 2>/dev/null' "$omp" | jq -e --arg s "${model%%:*}" 'any(.models[]; .selector == $s)' >/dev/null; then
      # Older omp (19.4) rejects a `:level` suffix on --model; --thinking works in every version.
      omp_args+=(--model "${model%%:*}")
      [[ "$model" == *:* ]] && omp_args+=(--thinking "${model#*:}")
    else
      model_note="$model isn't available on $machine, so this run uses omp's default model."
    fi
  fi

  { cat <<EOF
# Remote subagent run $id

You are a subagent on Datadog Workspace \`$machine\`, working for an orchestrator on Saje's laptop.
Only this brief, the worktree and the input files reach you; you can't see the laptop or its files.

- Worktree: \`$worktree\` at commit \`$sha\`${write:+, on branch \`$write\`}. $( [[ -n "$write" ]] && echo "Work only there; commit and push your branch." || echo "Leave it unchanged." )
- Inputs: \`$run/inputs/\`.
- **Your final reply is the result:** the orchestrator gets it word for word, so make it complete
  and self-contained. If your tools can write files, files for the orchestrator go in
  \`$run/out/\` (plain names, no folders); otherwise put their contents in the reply.
- If \`$run/started\` exists, you are resuming after a restart: check the worktree's state and carry
  on from there. Otherwise, if your tools can write files, write \`$run/started\` now.

---

EOF
    cat "$brief"; } | hc file write --on "$machine" "$run/brief.md" >/dev/null || die "couldn't copy the brief"

  start || die "hc run failed on $machine"
  save || die "couldn't record run $id (it's running as $target on $machine)"
  echo "id=$id machine=$machine target=$target sha=$sha worktree=$worktree"
  [[ -z "$model_note" ]] || echo "note: $model_note"
}

cmd_status() { load "$1"; run_status; }

cmd_collect() {
  load "$1"
  local st ok=true f files
  st=$(run_status)
  case "$st" in
    running|unreachable) echo "$st: $target" >&2; exit 3 ;;
    lost) echo "lost: $target ended before omp did; remote-task.sh resume $id" >&2; exit 5 ;;
  esac
  # shellcheck disable=SC2016
  remote 60 'cat "$1/answer.md"' "$run" || { ok=false; echo "couldn't read the answer from $machine" >&2; }
  mkdir -p "$reg/$id/out"
  # shellcheck disable=SC2016
  files=$(remote 60 'cd "$1/out" && for f in *; do [ -f "$f" ] && [ ! -L "$f" ] && printf "%s\n" "$f"; done; true' "$run") \
    || { ok=false; echo "couldn't list out/ on $machine" >&2; }
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    # Only plain names land in out/: a path or a dot name could reach the sourced record.
    name_ok "$f" || { ok=false; echo "skipped out file with an unsafe name: $f" >&2; continue; }
    if hc file read --on "$machine" "$run/out/$f" </dev/null >"$reg/$id/out/.$f.tmp"; then
      mv -f "$reg/$id/out/.$f.tmp" "$reg/$id/out/$f"
    else
      rm -f "$reg/$id/out/.$f.tmp"; ok=false; echo "couldn't copy out/$f" >&2
    fi
  done <<<"$files"
  [[ -n "$(ls -A "$reg/$id/out")" ]] && echo "(out files: $reg/$id/out/)" >&2
  $ok || { echo "collect incomplete; the terminal is kept: run collect again" >&2; exit 1; }
  hc rm "$target" </dev/null >/dev/null 2>&1
  [[ "$st" == "done" ]] || { echo "$st" >&2; exit 1; }
}

cmd_resume() {
  load "$1"
  case "$(run_status)" in lost|failed:*) ;; *) die "$id is still running, unreachable, or already done" ;; esac
  hc rm "$target" </dev/null >/dev/null 2>&1
  start || die "hc run failed on $machine"
  save || die "couldn't record the new target $target for $id"
  echo "id=$id machine=$machine target=$target"
}

cmd_rm() {
  load "$1"
  local ok=true
  hc kill "$target" </dev/null >/dev/null 2>&1; hc rm "$target" </dev/null >/dev/null 2>&1
  # shellcheck disable=SC2016
  remote 120 '[ ! -e "$1" ] || git -C "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)/.." worktree remove --force "$1"' "$worktree" \
    || { ok=false; echo "worktree left in place on $machine: $worktree" >&2; }
  # shellcheck disable=SC2016
  remote 60 'rm -rf "$1"' "$run" || { ok=false; echo "run folder left in place on $machine: $run" >&2; }
  $ok || die "kept the record for $id; run rm again once $machine answers"
  rm -rf "${reg:?}/$id" "$reg/$id.env"
}

case "${1:-}" in
  spawn) shift; cmd_spawn "$@" ;;
  status|collect|resume|rm) c="$1"; shift; "cmd_$c" "$@" ;;
  *) sed -n '2,/^set -uo/{/^#/p;}' "$0" | sed 's/^# \{0,1\}//'; exit 64 ;;
esac
