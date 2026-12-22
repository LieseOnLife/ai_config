#!/bin/sh
# List the GPT models the public Datadog AI Gateway serves on the oai-codex route (the one
# ai-gw-openai uses via ~/.pi/agent/public-gateway.json), newest first:
# one "<version> <variant> <id>" line each, e.g. "6.2 sol openai/gpt-6.2-sol".
# Only plain release variants (Sol, Terra, Luna, Astra, ...): dated snapshots and the -pro, -mini,
# -nano, -codex and -healthcare builds are left out. Never sends x-provider-account, so gated
# accounts (OpenAI-security and the like) are never listed.
# Exit 1 when the key can't be minted, the gateway can't be reached, or its catalog is unusable.
set +x  # the key must never reach a trace
set -eu
set +a  # never auto-export the key into curl's environment
unset key
dda=$(command -v dd-auth 2>/dev/null || echo /opt/dogbrew/bin/dd-auth)
key=$("$dda" --domain app.datadoghq.com --inject-scopes ai_gateway_usage --output 2>/dev/null \
  | sed -n 's/^DD_APP_KEY=//p' | head -1) || true
[ -n "$key" ] || { echo "no AI Gateway key: dd-auth failed (try 'ddtool auth login')" >&2; exit 1; }
out=$(mktemp); trap 'rm -f "$out"' EXIT
# -q first: skip ~/.curlrc. The header goes in on stdin, so it never shows in the process list.
code=$(printf 'header = "Authorization: Bearer %s"\n' "$key" \
  | curl -q -s -K - -o "$out" -w '%{http_code}' -H 'x-ai-gateway-provider: oai-codex' \
    https://ai-gateway.datadoghq.com/ai/v1/models) || code=000
unset key
case "$code" in 200) ;; *[!0-9]*|'') echo "AI Gateway /v1/models failed" >&2; exit 1 ;;
  *) echo "AI Gateway /v1/models returned HTTP $code" >&2; exit 1 ;; esac
ids=$(jq -er '.data | if length > 0 then .[].id else error("empty catalog") end' "$out" 2>/dev/null) \
  || { echo "AI Gateway returned an empty or unreadable model catalog" >&2; exit 1; }
gpt=$(printf '%s\n' "$ids" \
  | sed -n 's#^oai-codex/\(gpt-.*\)$#openai/\1#p' \
  | grep -E '^openai/gpt-[0-9]+(\.[0-9]+)?-[a-z]+$' \
  | grep -vE -- '-(pro|mini|nano|codex|chat|search|healthcare)$') \
  || { echo "AI Gateway catalog lists no GPT release" >&2; exit 1; }
printf '%s\n' "$gpt" \
  | sed -E 's#^openai/gpt-([0-9]+(\.[0-9]+)?)-([a-z]+)$#\1 \3 &#' \
  | sort -t' ' -k1,1Vr -k2,2
