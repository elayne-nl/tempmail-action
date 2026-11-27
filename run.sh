#!/usr/bin/env bash
# Runs inside the composite action. Needs curl and jq (both on GitHub-hosted runners).
set -euo pipefail

BODY=$(mktemp); trap 'rm -f "$BODY"' EXIT
api() { # method path [curl args...] -> sets $STATUS and $RES (no subshell, so both survive)
    local method=$1 path=$2; shift 2
    STATUS=$(curl -sS -o "$BODY" -w '%{http_code}' -X "$method" -H "Authorization: Bearer $TM_KEY" -H 'Accept: application/json' "$@" "${TM_BASE%/}/api/v1$path")
    RES=$(cat "$BODY")
}

if [ "$TM_MODE" = create ]; then
    body=$(jq -nc --arg ns "$TM_NAMESPACE" '{namespace: ($ns | select(. != ""))}')
    api POST /inboxes -H 'Content-Type: application/json' -d "$body"; res=$RES
    [[ "$STATUS" == 20* ]] || { echo "::error::Could not create an inbox (HTTP $STATUS): $(jq -r '.message // .' <<<"$res")"; exit 1; }
    address=$(jq -r .data.address <<<"$res")
    echo "address=$address" >> "$GITHUB_OUTPUT"
    echo "Test inbox: \`$address\`" >> "$GITHUB_STEP_SUMMARY"
    exit 0
fi

[ "$TM_MODE" = check ] || { echo "::error::mode must be create or check"; exit 1; }
[ -n "$TM_ADDRESS" ] || { echo "::error::address is required for mode check"; exit 1; }
since=${TM_SINCE:-$(date -u -d '-10 minutes' +%Y-%m-%dT%H:%M:%SZ)}
deadline=$(( $(date +%s) + TM_TIMEOUT ))
message=''
while [ "$(date +%s)" -lt "$deadline" ]; do
    left=$(( deadline - $(date +%s) )); [ "$left" -gt 25 ] && left=25
    api GET /messages/wait -G --data-urlencode "to=$TM_ADDRESS" --data-urlencode "since=$since" --data-urlencode "subject=$TM_SUBJECT" --data-urlencode "timeout=$left"; res=$RES
    if [ "$STATUS" = 200 ]; then message=$res; break; fi
    [ "$STATUS" = 204 ] || { echo "::error::Waiting failed (HTTP $STATUS): $(jq -r '.message // .' <<<"$res")"; exit 1; }
done
[ -n "$message" ] || { echo "::error::No mail to $TM_ADDRESS within $TM_TIMEOUT s."; exit 1; }

id=$(jq -r .data.id <<<"$message")
api GET "/messages/$id/report"; report=$RES
score=$(jq -r .data.score <<<"$report")
{ echo "message-id=$id"; echo "score=$score"; } >> "$GITHUB_OUTPUT"
url=''
if [ "$TM_SHARE" = true ]; then
    api POST "/messages/$id/report/share"; url=$(jq -r .data.url <<<"$RES")
    echo "report-url=$url" >> "$GITHUB_OUTPUT"
fi

{
    echo "### Deliverability: $score/10"
    echo "Subject: $(jq -r '.data.subject // "(no subject)"' <<<"$message")"
    [ -n "$url" ] && echo "Report: $url"
    echo
    jq -r '.data.checks[] | select(.status == "fail" or .status == "warn") | "- **\(.status)** \(.title) \(.fix // "")"' <<<"$report"
} >> "$GITHUB_STEP_SUMMARY"

if [ -n "$TM_MIN" ] && awk -v s="$score" -v m="$TM_MIN" 'BEGIN { exit !(s < m) }'; then
    echo "::error::Deliverability score $score/10 is below $TM_MIN."
    jq -r '.data.checks[] | select(.status == "fail" or .status == "warn") | "::warning::\(.title) \(.fix // "")"' <<<"$report"
    exit 1
fi
echo "Deliverability score $score/10."
