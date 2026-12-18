#!/usr/bin/env bash
# kb-capture fork helper.
#   capture.sh clone <kb checkout> <slug>   a new private clone for one capture; prints its path
#   capture.sh push <clone> "<fact>"        number the cNEW entry, commit, push to origin main;
#                                           prints "c<NNN> <short sha>"
# push exit codes: 2 bad input or draft, 3 page change conflicts with origin/main, 4 lint errors,
# 5 push failed. On 3-5 the draft stays in <clone>.draft/.
set -euo pipefail

RAW='raw/🧠 Corrections.md'
ROOT=${KB_CAPTURE_ROOT:-$HOME/.local/state/kb-captures}

die() { local code=$1; shift; echo "capture.sh: $*" >&2; exit "$code"; }

clone() {
  local kb=${1%/} slug=$2 dir
  [[ $slug =~ ^[A-Za-z0-9._-]+$ && $slug != . && $slug != .. ]] || die 2 "bad slug: '$slug'"
  [[ -d $kb/.git ]] || die 2 "$kb is not a git checkout"
  mkdir -p "$ROOT"
  dir=$(mktemp -d "$ROOT/$slug.XXXXXX")  # never reuses or deletes another capture's clone
  git clone -q "$kb" "$dir"
  git -C "$dir" remote set-url origin "$(git -C "$kb" remote get-url origin)"
  # Repo-local credential helpers (a workspace's work-account helper) come along.
  { git -C "$kb" config --local --get-regexp '^credential\.' || true; } | while read -r key value; do
    git -C "$dir" config --add "$key" "$value"
  done
  git -C "$dir" pull -q --ff-only origin main
  echo "$dir"
}

next_id() { # highest cNNN in RAW, plus one
  local n
  n=$({ grep -o '^### c[0-9][0-9]*' "$RAW" || true; } | sed 's/^### c//' | sort -n | tail -1)
  printf 'c%03d' $((10#${n:-0} + 1))
}

append() { # file, text file: add the text on a fresh line
  [[ ! -s $1 || -z $(tail -c 1 "$1") ]] || printf '\n' >> "$1"
  sed "s/cNEW/$id/g" "$2" >> "$1"
  [[ -z $(tail -c 1 "$1") ]] || printf '\n' >> "$1"
}

push() {
  local dir=${1%/} fact=$2 draft
  [[ -n $dir && -d $dir/.git ]] || die 2 "$dir is not a git checkout"
  dir=$(cd "$dir" && pwd -P)
  [[ $dir == "$(cd "$ROOT" && pwd -P)"/* ]] || die 2 "$dir is not a capture clone under $ROOT"
  [[ -n $fact ]] || die 2 "empty fact"
  draft=$dir.draft
  cd "$dir"
  grep -q '^### cNEW$' "$RAW" || die 2 "no '### cNEW' entry in $RAW"
  [[ -z $(git log origin/main..HEAD --oneline) ]] || die 2 "leave the capture uncommitted; capture.sh commits it"
  rm -rf "$draft"; mkdir -p "$draft"
  git add -A -N .
  # raw and log only grow at their end: keep the appended text, replay it on the latest main.
  local f len
  for f in "$RAW" log.md; do
    len=$(git show "HEAD:$f" | wc -c | tr -d ' ')
    cmp -s -n "$len" <(git show "HEAD:$f") "$f" || die 2 "$f changed above its end; only append to it"
    tail -c +"$((len + 1))" "$f" > "$draft/${f##*/}.add"
    [[ -n $(tr -d '[:space:]' < "$draft/${f##*/}.add") ]] || die 2 "nothing appended to $f"
  done
  git diff HEAD -- . ":(exclude)$RAW" ':(exclude)log.md' > "$draft/pages.patch"
  git diff HEAD --name-only -- pages | grep -q . || die 2 "no page under pages/ changed"

  local id patch pages=() index err
  for _ in 1 2 3; do
    git fetch -q origin main
    git reset -q --hard origin/main
    id=$(next_id)
    patch=$draft/pages.$id.patch
    sed "s/cNEW/$id/g" "$draft/pages.patch" > "$patch"
    if ! git apply --3way --whitespace=nowarn "$patch" >/dev/null 2>&1; then
      git reset -q --hard origin/main
      die 3 "the page change conflicts with origin/main; draft kept in $draft"
    fi
    append "$RAW" "$draft/${RAW##*/}.add"
    append log.md "$draft/log.md.add"
    git add -A
    if git diff --cached -U0 | grep -E '^\+([^+]|$).*\bcNEW\b' >/dev/null; then
      git reset -q --hard origin/main
      die 2 "cNEW left after numbering; draft kept in $draft"
    fi
    pages=()
    while IFS= read -r -d '' f; do pages+=("$f"); done < <(git diff --cached --name-only -z --diff-filter=ACMR -- pages)
    index=
    [[ -n $(git diff --cached --name-only --diff-filter=ADR -- pages index.md) || -n $(git diff --cached --name-only -- index.md) ]] && index=--index
    if ! err=$(python3 scripts/kb-lint.py $index "${pages[@]}" 2>&1); then
      git reset -q --hard origin/main
      die 4 "lint failed; draft kept in $draft"$'\n'"$err"
    fi
    git commit -q -m "🧠 Capture $id: $fact"
    if err=$(git push -q origin HEAD:main 2>&1); then
      rm -rf "$draft"
      echo "$id $(git rev-parse --short HEAD)"
      return 0
    fi
    # Only a rejection because main moved is worth another try.
    grep -q -i -e 'non-fast-forward' -e 'fetch first' -e 'rejected' <<<"$err" || die 5 "push failed; draft kept in $draft"$'\n'"$err"
  done
  die 5 "push rejected 3 times; draft kept in $draft"$'\n'"$err"
}

case ${1:-} in
  clone) [[ $# -eq 3 ]] || die 2 "usage: capture.sh clone <kb checkout> <slug>"; clone "$2" "$3" ;;
  push)  [[ $# -eq 3 ]] || die 2 "usage: capture.sh push <clone> \"<fact>\""; push "$2" "$3" ;;
  *)     die 2 "usage: capture.sh clone|push …" ;;
esac
