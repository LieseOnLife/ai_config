#!/usr/bin/env bash
# kb-capture fork helper.
#   capture.sh clone <kb checkout> <slug>   private clone for one capture; prints its path
#   capture.sh push <clone> "<fact>"        number the cNEW entry, commit, push to origin main;
#                                           prints "c<NNN> <short sha>"
# push exit codes: 2 bad draft, 3 page change conflicts with origin/main, 4 lint errors,
# 5 push kept failing. On 3-5 the draft stays in <clone>.draft/.
set -euo pipefail

RAW='raw/🧠 Corrections.md'

die() { local code=$1; shift; echo "capture.sh: $*" >&2; exit "$code"; }

clone() {
  local kb=$1 slug=$2 dir=$HOME/.local/state/kb-captures/$2
  [[ -d $kb/.git ]] || die 2 "$kb is not a git checkout"
  mkdir -p "${dir%/*}"
  rm -rf "$dir" "$dir.draft"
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
  n=$(grep -o '^### c[0-9][0-9]*' "$RAW" | sed 's/^### c//' | sort -n | tail -1)
  printf 'c%03d' $((10#${n:-0} + 1))
}

push() {
  local dir=$1 fact=$2 draft=$1.draft
  cd "$dir"
  grep -q '^### cNEW$' "$RAW" || die 2 "no '### cNEW' entry in $RAW"
  rm -rf "$draft"; mkdir -p "$draft"
  git add -A -N .
  # raw and log only grow at their end: keep the appended text, replay it on the latest main.
  local f len
  for f in "$RAW" log.md; do
    len=$(git show "HEAD:$f" | wc -c | tr -d ' ')
    cmp -s -n "$len" <(git show "HEAD:$f") "$f" || die 2 "$f changed above its end; only append to it"
    tail -c +"$((len + 1))" "$f" > "$draft/${f##*/}.add"
    [[ -s $draft/${f##*/}.add ]] || die 2 "nothing appended to $f"
  done
  git diff HEAD -- . ":(exclude)$RAW" ':(exclude)log.md' > "$draft/pages.patch"

  local try id patch pages=() new lint
  for try in 1 2 3; do
    git fetch -q origin main
    git reset -q --hard origin/main
    id=$(next_id)
    patch=$draft/pages.$id.patch
    sed "s/cNEW/$id/g" "$draft/pages.patch" > "$patch"
    if [[ -s $patch ]] && ! git apply --3way --whitespace=nowarn "$patch" >/dev/null 2>&1; then
      git reset -q --hard origin/main
      die 3 "the page change conflicts with origin/main; draft kept in $draft"
    fi
    sed "s/cNEW/$id/g" "$draft/${RAW##*/}.add" >> "$RAW"
    sed "s/cNEW/$id/g" "$draft/log.md.add" >> log.md
    git add -A
    ! git grep -q -w cNEW -- . || die 2 "cNEW left after numbering"
    pages=()
    while IFS= read -r -d '' f; do pages+=("$f"); done < <(git diff --cached --name-only -z -- pages)
    new=$(git diff --cached --name-only -z --diff-filter=A -- pages | tr -d '\0')
    if (( ${#pages[@]} )); then
      if ! lint=$(python3 scripts/kb-lint.py ${new:+--index} "${pages[@]}" 2>&1); then
        git reset -q --hard origin/main
        die 4 "lint failed; draft kept in $draft"$'\n'"$lint"
      fi
    fi
    git commit -q -m "🧠 Capture $id: $fact"
    if git push -q origin HEAD:main 2>/dev/null; then
      rm -rf "$draft"
      echo "$id $(git rev-parse --short HEAD)"
      return 0
    fi
  done
  die 5 "push to origin main failed 3 times; draft kept in $draft"
}

case ${1:-} in
  clone) [[ $# -eq 3 ]] || die 2 "usage: capture.sh clone <kb checkout> <slug>"; clone "$2" "$3" ;;
  push)  [[ $# -eq 3 ]] || die 2 "usage: capture.sh push <clone> \"<fact>\""; push "$2" "$3" ;;
  *)     die 2 "usage: capture.sh clone|push …" ;;
esac
