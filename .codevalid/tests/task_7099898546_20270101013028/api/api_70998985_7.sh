#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
TOKEN_1=""
TOKEN_2=""
USER_1_ID=""
USER_2_ID=""

# Given
cv_step Given "Two signed-in customers who are not admins" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"cust1_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
USER_1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
TOKEN_1=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/auth/signup "{\"email\":\"cust2_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
USER_2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
TOKEN_2=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer 1 tries to mark their own or another account as admin" $LINENO
cv_http PUT "/api/users/$USER_1_ID/admin" '{"is_admin":true}' -H "Authorization: Bearer $TOKEN_1"
SELF_STATUS="$CV_HTTP_STATUS"

cv_http PUT "/api/users/$USER_2_ID/admin" '{"is_admin":true}' -H "Authorization: Bearer $TOKEN_1"
OTHER_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "Both attempts are refused and neither account becomes admin" $LINENO
# Outcomes:
# 1. Attempt to mark self is refused with HTTP 403
# 2. Attempt to mark other account is refused with HTTP 403
# 3. Customer 1 is still not admin
# 4. Customer 2 is still not admin
[ "$SELF_STATUS" = "403" ] || cv_fail "expected HTTP 403 marking self got $SELF_STATUS" $LINENO # 1
[ "$OTHER_STATUS" = "403" ] || cv_fail "expected HTTP 403 marking other got $OTHER_STATUS" $LINENO # 2

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_1"
IS_ADMIN_1=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$IS_ADMIN_1" = "false" ] || cv_fail "expected user 1 is_admin false got $IS_ADMIN_1" $LINENO # 3

cv_http GET /api/me 200 -H "Authorization: Bearer $TOKEN_2"
IS_ADMIN_2=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$IS_ADMIN_2" = "false" ] || cv_fail "expected user 2 is_admin false got $IS_ADMIN_2" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_1" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_2" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_7"
