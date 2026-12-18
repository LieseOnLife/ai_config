#!/usr/bin/env bash
# Keep the account token out of the command line and terminal transcript.
set +x
set -uo pipefail
case "${1:-} ${2:-}" in
  'pr list'|'pr view'|'pr create'|'pr edit') ;;
  *) echo 'gh-as-liese: only pr list, view, create and edit are allowed' >&2; exit 2 ;;
esac
unset GH_TOKEN GITHUB_TOKEN
GH_TOKEN=$(gh auth token -h github.com --user LieseOnLife) || exit 1
[[ -n $GH_TOKEN ]] || { echo 'gh-as-liese: empty token' >&2; exit 1; }
export GH_TOKEN
exec gh "$@"
