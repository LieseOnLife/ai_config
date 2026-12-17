#!/bin/sh
# List the GPT models the Datadog AI Gateway serves on its normal OpenAI route, newest first:
# one "<version> <variant> <id>" line each, e.g. "6.2 sol openai/gpt-6.2-sol".
# Only plain release variants (Sol, Terra, Luna, Astra, ...): dated snapshots and the -pro, -mini,
# -nano, -codex and -healthcare builds are left out. Never sends x-provider-account, so gated
# accounts (OpenAI-security and the like) are never listed.
# Exit 1 when the token can't be minted, the gateway can't be reached, or its catalog is unusable.
set +x  # the token must never reach a trace
set -eu
token=$(ddtool auth token rapid-ai-platform --datacenter us1.ddbuild.io 2>/dev/null \
  | grep -E '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$' | head -1) || true
[ -n "$token" ] || { echo "no AI Gateway token: run 'ddtool auth login'" >&2; exit 1; }
out=$(mktemp); trap 'rm -f "$out"' EXIT
# -q first: skip ~/.curlrc. The header goes in on stdin, so it never shows in the process list.
code=$(printf 'header = "Authorization: Bearer %s"\n' "$token" \
  | curl -q -s -K - -o "$out" -w '%{http_code}' -H 'source: pi' -H 'org-id: 2' \
    https://ai-gateway.us1.ddbuild.io/v1/models) || code=000
unset token
case "$code" in 200) ;; *[!0-9]*|'') echo "AI Gateway /v1/models failed" >&2; exit 1 ;;
  *) echo "AI Gateway /v1/models returned HTTP $code" >&2; exit 1 ;; esac
ids=$(jq -er '.data | if length > 0 then .[].id else error("empty catalog") end' "$out" 2>/dev/null) \
  || { echo "AI Gateway returned an empty or unreadable model catalog" >&2; exit 1; }
gpt=$(printf '%s\n' "$ids" \
  | grep -E '^openai/gpt-[0-9]+(\.[0-9]+)?-[a-z]+$' \
  | grep -vE -- '-(pro|mini|nano|codex|chat|search|healthcare)$') \
  || { echo "AI Gateway catalog lists no GPT release" >&2; exit 1; }
printf '%s\n' "$gpt" \
  | sed -E 's#^openai/gpt-([0-9]+(\.[0-9]+)?)-([a-z]+)$#\1 \3 &#' \
  | sort -t' ' -k1,1Vr -k2,2
