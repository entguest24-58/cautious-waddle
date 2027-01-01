#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL_REG="ann_${SUFFIX}@shop.com"
EMAIL_INPUT="  Ann_${SUFFIX}@Shop.com  "
PASSWORD="password123"
USER_ID=""
TOKEN=""

# Given
cv_step Given "Customer is registered as ann@shop.com" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_REG\",\"password\":\"$PASSWORD\"}" 201
USER_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
INITIAL_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
cv_http POST /api/auth/logout -H "Authorization: Bearer $INITIAL_TOKEN"

# When
cv_step When "Customer signs in with ' Ann@Shop.com ' differing in case and spaces" $LINENO
cv_http POST /api/auth/login "{\"email\":\"$EMAIL_INPUT\",\"password\":\"$PASSWORD\"}"

# Then
cv_step Then "Sign-in succeeds as that same customer" $LINENO
# Outcomes:
# 1. Sign-in succeeds with HTTP 200
# 2. Response user email is normalized email
# 3. Response user id matches registered customer id
# 4. Token is returned and GET /api/me confirms identity
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

RES_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$RES_EMAIL" = "$EMAIL_REG" ] || cv_fail "expected normalized email $EMAIL_REG got $RES_EMAIL" $LINENO # 2

RES_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
[ "$RES_ID" = "$USER_ID" ] || cv_fail "expected user id $USER_ID got $RES_ID" $LINENO # 3

TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
[ -n "$TOKEN" ] && [ "$TOKEN" != "null" ] || cv_fail "expected token in login response" $LINENO # 4

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN"
ME_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
[ "$ME_ID" = "$USER_ID" ] || cv_fail "expected /api/me user id $USER_ID got $ME_ID" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
if [ -n "$TOKEN" ]; then
  cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN" || true
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_11"
