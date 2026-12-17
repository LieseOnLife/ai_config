#!/usr/bin/env bash
# Keep the account token out of the command line and terminal transcript.
set -uo pipefail
GH_TOKEN=$(gh auth token --user LieseOnLife) || exit 1
export GH_TOKEN
exec gh "$@"
