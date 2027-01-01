#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL_A="a_${SUFFIX}@shop.com"
EMAIL_B="b_${SUFFIX}@shop.com"
HACK_EMAIL="hacked_${SUFFIX}@shop.com"
PASSWORD="password123"
USER_A_ID=""
TOKEN_A=""
TOKEN_B=""

# Given
cv_step Given "Customer A and Customer B both have accounts" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_A\",\"password\":\"$PASSWORD\"}" 201
USER_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_B\",\"password\":\"$PASSWORD\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer B tries to change Customer A's profile email" $LINENO
cv_http PATCH "/api/users/$USER_A_ID" "{\"email\":\"$HACK_EMAIL\"}" -H "Authorization: Bearer $TOKEN_B"

# Then
cv_step Then "Request is refused and Customer A's email is unchanged" $LINENO
# Outcomes:
# 1. Request is refused with HTTP 403 Forbidden
# 2. Customer A's email remains unchanged
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_A"
ACTUAL_A_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$ACTUAL_A_EMAIL" = "$EMAIL_A" ] || cv_fail "expected A's email to stay $EMAIL_A got $ACTUAL_A_EMAIL" $LINENO # 2

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_9"
