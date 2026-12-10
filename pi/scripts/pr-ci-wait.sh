#!/usr/bin/env bash
# pr-ci-wait.sh <PR URL> [--sha <head sha>] [--timeout <seconds>] [--interval <seconds>]
# Waits, without an LLM, until every check on the PR has finished, ignoring devflow/mergegate
# (it waits on an approval, not on CI). Run it as one async bash job after each push.
# Run it from a checkout of the PR's repo: on workspaces the dogbrew gh shim picks the GitHub
# account from the current directory's remote, and elsewhere ddoghq calls return 401.
# Prints each failed check with its link, then the PR comments posted since the head commit.
# Exit 0: all passed or skipped. 1: a check failed or was cancelled. 3: no checks reported
# (repos without CI, like ai_config). 124: timed out with checks still pending; run it again.
# 2: bad usage or gh errors.
set -euo pipefail

url="" sha="" timeout=3300 interval=60
(($#)) || { echo "usage: $0 <PR URL> [--sha <sha>] [--timeout <s>] [--interval <s>]" >&2; exit 2; }
url="$1"; shift
while (($#)); do
  (($# >= 2)) || { echo "$1 needs a value" >&2; exit 2; }
  case "$1" in
    --sha) sha="$2" ;;
    --timeout) timeout="$2" ;;
    --interval) interval="$2" ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift 2
done
[[ "$url" =~ ^https://github\.com/[^/]+/[^/]+/pull/[0-9]+$ ]] || { echo "not a PR URL: $url" >&2; exit 2; }
[[ "$timeout" =~ ^[0-9]+$ && "$interval" =~ ^[0-9]+$ && "$interval" -gt 0 ]] || { echo "--timeout and --interval take whole seconds" >&2; exit 2; }

deadline=$((SECONDS + timeout))
no_checks_grace=$((timeout < 300 ? timeout : 300))
no_checks_since=""
view_failures=0 checks_failures=0 head=""
err=$(mktemp)
trap 'rm -f "$err"' EXIT

pr_field() { gh pr view "$url" --json "$1" -q "$2"; }

# A gh call failed: give up with exit 2 after 5 in a row or at the deadline, else wait and retry.
retry_or_fail() {
  if (($2 > 5 || SECONDS >= deadline)); then echo "$1 keeps failing for $url: $(head -c 300 "$err")" >&2; exit 2; fi
  sleep "$interval"
}

# Comments and reviews since the head commit, so the agent knows whether step 4 has work.
comment_summary() {
  local h=$1 since
  [[ -n "$h" ]] || h=$(pr_field headRefOid .headRefOid 2>/dev/null) || return 0
  since=$(gh api "repos/$(sed -E 's#https://github.com/([^/]+/[^/]+)/pull/.*#\1#' <<<"$url")/commits/$h" -q .commit.committer.date 2>/dev/null) || return 0
  gh pr view "$url" --json comments,reviews 2>/dev/null | jq -r --arg s "$since" '
    [(.comments[] | {who: .author.login, at: .createdAt}), (.reviews[] | {who: .author.login, at: .submittedAt})]
    | map(select(.at > $s)) as $new
    | "comments since head: \($new | length)"
      + (if ($new | length) > 0 then " (" + ([$new[].who] | unique | join(", ")) + ")" else "" end)' || true
}

while :; do
  # A just-pushed head can take a moment to show up on the PR.
  if [[ -n "$sha" ]]; then
    if ! head=$(pr_field headRefOid .headRefOid 2>"$err"); then
      view_failures=$((view_failures + 1)); retry_or_fail "gh pr view" "$view_failures"; continue
    fi
    view_failures=0
    if [[ "$head" != "$sha"* ]]; then
      ((SECONDS < deadline)) || { echo "PR head is $head, not $sha, after ${timeout}s" >&2; exit 124; }
      sleep "$interval"; continue
    fi
  fi

  # gh exits nonzero while checks are pending or failing, and prints only an error when there
  # are none yet; the JSON is what counts.
  raw=$(gh pr checks "$url" --json name,state,bucket,link 2>"$err" || true)
  if [[ -z "$raw" ]] && grep -q "no checks reported" "$err"; then
    raw="[]"
  elif ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$raw"; then
    checks_failures=$((checks_failures + 1)); retry_or_fail "gh pr checks" "$checks_failures"; continue
  fi
  checks_failures=0
  checks=$(jq -c '[.[] | select(.name != "devflow/mergegate")]' <<<"$raw")
  total=$(jq length <<<"$checks")

  # "No checks" only when the PR has none at all, for 5 minutes after its head is current
  # (or until the deadline, when --timeout is shorter than that).
  if [[ $(jq length <<<"$raw") == 0 ]]; then
    no_checks_since=${no_checks_since:-$SECONDS}
    if ((SECONDS - no_checks_since >= no_checks_grace || SECONDS >= deadline)); then
      echo "no checks reported for $url"; comment_summary "$head"; exit 3
    fi
  else
    no_checks_since=""
    if ((total > 0)) && [[ $(jq '[.[] | select(.bucket == "pending")] | length' <<<"$checks") == 0 ]]; then
      break
    fi
  fi
  if ((SECONDS >= deadline)); then
    echo "still pending after ${timeout}s:"
    jq -r '.[] | select(.bucket == "pending") | "  PEND \(.name)"' <<<"$checks"
    ((total > 0)) || echo "  (only devflow/mergegate is reported; CI hasn't registered its checks yet)"
    exit 124
  fi
  sleep "$interval"
done

[[ -n "$head" ]] || head=$(pr_field headRefOid .headRefOid 2>/dev/null) || head=""
jq -r --arg h "${head:0:12}" '"checks @\($h): " + ([group_by(.bucket)[] | "\(.[0].bucket)=\(length)"] | join(" "))' <<<"$checks"
jq -r '.[] | select(.bucket == "fail" or .bucket == "cancel") | "  FAIL \(.name) -> \(.link)"' <<<"$checks"

comment_summary "$head"

[[ $(jq '[.[] | select(.bucket == "fail" or .bucket == "cancel")] | length' <<<"$checks") == 0 ]]
