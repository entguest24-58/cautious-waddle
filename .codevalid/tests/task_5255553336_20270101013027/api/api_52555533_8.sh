#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL_A="a_${SUFFIX}@shop.com"
EMAIL_B="b_${SUFFIX}@shop.com"
TARGET_EMAIL="target_${SUFFIX}@shop.com"
PASSWORD="password123"
TOKEN_A=""
TOKEN_B=""
TMP_DIR="$(mktemp -d)"

# Given
cv_step Given "Two registered customers and an unused target email" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_A\",\"password\":\"$PASSWORD\"}" 201
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_B\",\"password\":\"$PASSWORD\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Both customers edit their profiles to the same email at the same moment" $LINENO
command curl -sS -X PATCH "$BASE_URL/api/me" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN_A" \
  --data "{\"email\":\"$TARGET_EMAIL\"}" \
  -w '%{http_code}' -o "$TMP_DIR/body_a.json" > "$TMP_DIR/status_a.txt" &
PID_A=$!

command curl -sS -X PATCH "$BASE_URL/api/me" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN_B" \
  --data "{\"email\":\"$TARGET_EMAIL\"}" \
  -w '%{http_code}' -o "$TMP_DIR/body_b.json" > "$TMP_DIR/status_b.txt" &
PID_B=$!

wait "$PID_A" "$PID_B"

STATUS_A=$(cat "$TMP_DIR/status_a.txt")
STATUS_B=$(cat "$TMP_DIR/status_b.txt")

# Then
cv_step Then "At most one account has the target email and the other is refused with email unchanged" $LINENO
# Outcomes:
# 1. Exactly one request succeeds with HTTP 200
# 2. Exactly one request is refused with HTTP 409
# 3. Exactly one account has target email and the refused customer keeps their original email
SUCCESSES=0
REFUSALS=0

if [ "$STATUS_A" = "200" ]; then SUCCESSES=$((SUCCESSES + 1)); fi
if [ "$STATUS_B" = "200" ]; then SUCCESSES=$((SUCCESSES + 1)); fi
if [ "$STATUS_A" = "409" ]; then REFUSALS=$((REFUSALS + 1)); fi
if [ "$STATUS_B" = "409" ]; then REFUSALS=$((REFUSALS + 1)); fi

[ "$SUCCESSES" = "1" ] || cv_fail "expected exactly 1 success got $SUCCESSES (A=$STATUS_A, B=$STATUS_B)" $LINENO # 1
[ "$REFUSALS" = "1" ] || cv_fail "expected exactly 1 refusal got $REFUSALS (A=$STATUS_A, B=$STATUS_B)" $LINENO # 2

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_A"
CURRENT_A_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_B"
CURRENT_B_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')

if [ "$STATUS_A" = "200" ]; then
  [ "$CURRENT_A_EMAIL" = "$TARGET_EMAIL" ] || cv_fail "expected A email to be $TARGET_EMAIL got $CURRENT_A_EMAIL" $LINENO # 3
  [ "$CURRENT_B_EMAIL" = "$EMAIL_B" ] || cv_fail "expected B email to remain $EMAIL_B got $CURRENT_B_EMAIL" $LINENO # 3
else
  [ "$CURRENT_B_EMAIL" = "$TARGET_EMAIL" ] || cv_fail "expected B email to be $TARGET_EMAIL got $CURRENT_B_EMAIL" $LINENO # 3
  [ "$CURRENT_A_EMAIL" = "$EMAIL_A" ] || cv_fail "expected A email to remain $EMAIL_A got $CURRENT_A_EMAIL" $LINENO # 3
fi

# Cleanup
cv_step Cleanup "Remove temp directory and log out customers" $LINENO
rm -rf "$TMP_DIR"
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_8"
