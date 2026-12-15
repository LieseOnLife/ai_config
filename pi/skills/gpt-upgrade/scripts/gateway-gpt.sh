#!/bin/sh
# List the GPT models the Datadog AI Gateway serves on its normal OpenAI route, newest first:
# one "<version> <variant> <id>" line each, e.g. "6.2 sol openai/gpt-6.2-sol".
# Only plain release variants (Sol, Terra, Luna, Astra, ...): dated snapshots and the -pro, -mini,
# -nano, -codex and -healthcare builds are left out. Never sends x-provider-account, so gated
# accounts (OpenAI-security and the like) are never listed.
# Exit 1 when the gateway can't be reached or the token can't be minted (run `ddtool auth login`).
set -eu
token=$(ddtool auth token rapid-ai-platform --datacenter us1.ddbuild.io 2>/dev/null \
  | grep -E '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$' | head -1) || true
[ -n "$token" ] || { echo "no AI Gateway token: run 'ddtool auth login'" >&2; exit 1; }
out=$(mktemp); trap 'rm -f "$out"' EXIT
code=$(printf 'header = "Authorization: Bearer %s"\n' "$token" \
  | curl -s -K - -o "$out" -w '%{http_code}' -H 'source: pi' -H 'org-id: 2' \
    https://ai-gateway.us1.ddbuild.io/v1/models) || code=000
[ "$code" = 200 ] || { echo "AI Gateway /v1/models returned HTTP $code" >&2; exit 1; }
jq -r '.data[].id' "$out" \
  | grep -E '^openai/gpt-[0-9]+(\.[0-9]+)?-[a-z]+$' \
  | grep -vE -- '-(pro|mini|nano|codex|chat|search|healthcare)$' \
  | sed -E 's#^openai/gpt-([0-9]+(\.[0-9]+)?)-([a-z]+)$#\1 \3 &#' \
  | sort -t' ' -k1,1Vr -k2,2
