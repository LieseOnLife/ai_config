#!/bin/sh
# Runs gh as one signed-in account without the token ever appearing in a command line.
# Usage: gh-as.sh <gh-user> <gh args...>
user=$1; shift
GH_TOKEN="$(gh auth token --user "$user")" || exit 1
export GH_TOKEN
exec gh "$@"
