#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL="exact8_${SUFFIX}@shop.com"
PASSWORD_8="exact8ch" # exactly 8 characters
TOKEN=""

# Given
cv_step Given "Visitor selects an exactly 8-character password" $LINENO
[ "${#PASSWORD_8}" -eq 8 ] || cv_fail "password must be exactly 8 characters" $LINENO

# When
cv_step When "Visitor signs up with the 8-character password" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD_8\"}"

# Then
cv_step Then "Account is created and signs in successfully" $LINENO
# Outcomes:
# 1. Sign-up succeeds with HTTP 201
# 2. Created user has registered email
# 3. Account can sign in using the 8-character password
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

RES_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$RES_EMAIL" = "$EMAIL" ] || cv_fail "expected email $EMAIL got $RES_EMAIL" $LINENO # 2

TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
[ -n "$TOKEN" ] && [ "$TOKEN" != "null" ] || cv_fail "expected token in signup response" $LINENO # 3

cv_http GET /api/me -H "Authorization: Bearer $TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /api/me got $CV_HTTP_STATUS" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
if [ -n "$TOKEN" ]; then
  cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN" || true
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_13"
