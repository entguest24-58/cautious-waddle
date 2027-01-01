#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_1_TOKEN=""
ADMIN_2_ID=""
CUSTOMER_TOKEN=""

get_admin_token() {
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    ADMIN_1_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/signup '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "201" ]; then
    ADMIN_1_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}' 200
  ADMIN_1_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
}

# Given
cv_step Given "Two admins exist and a customer signs in" $LINENO
get_admin_token

cv_http POST /api/auth/signup "{\"email\":\"admin2_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
ADMIN_2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
cv_http PUT "/api/users/$ADMIN_2_ID/admin" '{"is_admin":true}' 200 -H "Authorization: Bearer $ADMIN_1_TOKEN"

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to remove admin status from Admin 2" $LINENO
cv_http PUT "/api/users/$ADMIN_2_ID/admin" '{"is_admin":false}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Attempt is refused and both accounts remain admin" $LINENO
# Outcomes:
# 1. Attempt is refused with HTTP 403
# 2. Admin 2 remains admin
# 3. Admin 1 remains admin
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/users 200 -H "Authorization: Bearer $ADMIN_1_TOKEN"
ADMIN_2_STATUS=$(echo "$CV_HTTP_BODY" | jq -r ".users[] | select(.id == $ADMIN_2_ID) | .is_admin")
[ "$ADMIN_2_STATUS" = "true" ] || cv_fail "expected Admin 2 is_admin true got $ADMIN_2_STATUS" $LINENO # 2

cv_http GET /api/me 200 -H "Authorization: Bearer $ADMIN_1_TOKEN"
ADMIN_1_STATUS=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$ADMIN_1_STATUS" = "true" ] || cv_fail "expected Admin 1 is_admin true got $ADMIN_1_STATUS" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out users" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_1_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_11"
