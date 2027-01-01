#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL_A="Ann_${SUFFIX}@Shop.com"
EMAIL_B="  ann_${SUFFIX}@shop.com  "
TMP_DIR="$(mktemp -d)"

# Given
cv_step Given "Two sign-up requests prepared with case and space variants of one email" $LINENO
cv_prereq "Creating temp directory for concurrency responses" $LINENO

# When
cv_step When "Both sign-up requests arrive at the same moment" $LINENO
command curl -sS -X POST "$BASE_URL/api/auth/signup" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"$EMAIL_A\",\"password\":\"password123\"}" \
  -w '%{http_code}' -o "$TMP_DIR/body_1.json" > "$TMP_DIR/status_1.txt" &
PID_1=$!

command curl -sS -X POST "$BASE_URL/api/auth/signup" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"$EMAIL_B\",\"password\":\"password123\"}" \
  -w '%{http_code}' -o "$TMP_DIR/body_2.json" > "$TMP_DIR/status_2.txt" &
PID_2=$!

wait "$PID_1" "$PID_2"

STATUS_1=$(cat "$TMP_DIR/status_1.txt")
STATUS_2=$(cat "$TMP_DIR/status_2.txt")

# Then
cv_step Then "Exactly one account exists and the other request is refused" $LINENO
# Outcomes:
# 1. Exactly one request succeeds with HTTP 201
# 2. Exactly one request is refused with HTTP 409
# 3. An account exists and can sign in with normalized email
SUCCESSES=0
REFUSALS=0

if [ "$STATUS_1" = "201" ]; then SUCCESSES=$((SUCCESSES + 1)); fi
if [ "$STATUS_2" = "201" ]; then SUCCESSES=$((SUCCESSES + 1)); fi
if [ "$STATUS_1" = "409" ]; then REFUSALS=$((REFUSALS + 1)); fi
if [ "$STATUS_2" = "409" ]; then REFUSALS=$((REFUSALS + 1)); fi

[ "$SUCCESSES" = "1" ] || cv_fail "expected exactly 1 success got $SUCCESSES (1=$STATUS_1, 2=$STATUS_2)" $LINENO # 1
[ "$REFUSALS" = "1" ] || cv_fail "expected exactly 1 refusal got $REFUSALS (1=$STATUS_1, 2=$STATUS_2)" $LINENO # 2

cv_http POST /api/auth/login "{\"email\":\"ann_${SUFFIX}@shop.com\",\"password\":\"password123\"}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected login to succeed got $CV_HTTP_STATUS" $LINENO # 3

TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# Cleanup
cv_step Cleanup "Remove temp directory and log out" $LINENO
rm -rf "$TMP_DIR"
if [ -n "$TOKEN" ]; then
  cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN" || true
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_6"
