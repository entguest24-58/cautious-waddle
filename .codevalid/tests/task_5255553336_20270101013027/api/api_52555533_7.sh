#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL_A="ann_${SUFFIX}@shop.com"
EMAIL_B="b_${SUFFIX}@shop.com"
NEW_EMAIL="  ANN_${SUFFIX}@shop.com  "
PASSWORD="password123"
TOKEN_A=""
TOKEN_B=""

# Given
cv_step Given "Customer A has ann@shop.com and Customer B has b@shop.com" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_A\",\"password\":\"$PASSWORD\"}" 201
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_B\",\"password\":\"$PASSWORD\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer B attempts to change email to ANN@shop.com" $LINENO
cv_http PATCH /api/me "{\"email\":\"$NEW_EMAIL\"}" -H "Authorization: Bearer $TOKEN_B"

# Then
cv_step Then "Change is refused, Customer B's email is unchanged, and only A has ann@shop.com" $LINENO
# Outcomes:
# 1. Profile change is refused with HTTP 409
# 2. Error message states email is already registered
# 3. Customer B's email stays unchanged as b@shop.com
# 4. Only Customer A has ann@shop.com
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

echo "$CV_HTTP_BODY" | grep -qi "already registered" || cv_fail "expected already registered message in $CV_HTTP_BODY" $LINENO # 2

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_B"
CURRENT_B_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$CURRENT_B_EMAIL" = "$EMAIL_B" ] || cv_fail "expected B's email to stay $EMAIL_B got $CURRENT_B_EMAIL" $LINENO # 3

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_A"
CURRENT_A_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$CURRENT_A_EMAIL" = "$EMAIL_A" ] || cv_fail "expected A's email to be $EMAIL_A got $CURRENT_A_EMAIL" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_7"
