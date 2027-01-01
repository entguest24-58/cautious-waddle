#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
ADMIN_1_ID=""
ADMIN_2_ID=""

get_admin_token() {
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    ADMIN_1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
    return 0
  fi
  cv_http POST /api/auth/signup '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "201" ]; then
    ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    ADMIN_1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
    return 0
  fi
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}' 200
  ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
  ADMIN_1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
}

# Given
cv_step Given "Exactly two admins exist by demoting any extra admins and adding Admin 2" $LINENO
get_admin_token

# Check existing admins and demote any admin other than Admin 1
cv_http GET /api/users 200 -H "Authorization: Bearer $ADMIN_TOKEN"
ADMIN_IDS=$(echo "$CV_HTTP_BODY" | jq -r ".users[] | select(.is_admin == true and .id != $ADMIN_1_ID) | .id")
DEMOTED_IDS="$ADMIN_IDS"
for A_ID in $ADMIN_IDS; do
  cv_http PUT "/api/users/$A_ID/admin" '{"is_admin":false}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"
done

# Now create Admin 2 so there are exactly two admins
cv_http POST /api/auth/signup "{\"email\":\"admin2_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
ADMIN_2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
cv_http PUT "/api/users/$ADMIN_2_ID/admin" '{"is_admin":true}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# Remove admin status from Admin 2 (leaving exactly one admin: Admin 1)
cv_http PUT "/api/users/$ADMIN_2_ID/admin" '{"is_admin":false}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Attempt to remove admin status from the only remaining admin" $LINENO
cv_http PUT "/api/users/$ADMIN_1_ID/admin" '{"is_admin":false}' -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Attempt is refused and the account stays admin and can manage products" $LINENO
# Outcomes:
# 1. Attempt is refused with HTTP 409 Conflict
# 2. Account stays admin (is_admin true)
# 3. Account can still manage products and stock
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/me 200 -H "Authorization: Bearer $ADMIN_TOKEN"
IS_STILL_ADMIN=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$IS_STILL_ADMIN" = "true" ] || cv_fail "expected is_admin true got $IS_STILL_ADMIN" $LINENO # 2

cv_http POST /api/products "{\"name\":\"StillAdmin-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN" # 3
PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')
cv_http PUT "/api/products/$PROD_ID/stock" '{"stock":9}' 200 -H "Authorization: Bearer $ADMIN_TOKEN" # 3

# Cleanup
cv_step Cleanup "Restore demoted admins and log out admin" $LINENO
for A_ID in ${DEMOTED_IDS:-}; do
  cv_http PUT "/api/users/$A_ID/admin" '{"is_admin":true}' -H "Authorization: Bearer $ADMIN_TOKEN" || true
done
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_10"
