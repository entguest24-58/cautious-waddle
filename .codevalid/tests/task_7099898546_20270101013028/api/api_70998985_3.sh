#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
NEW_ADMIN_TOKEN=""
NEW_USER_ID=""

get_admin_token() {
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/signup '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "201" ]; then
    ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}' 200
  ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
}

# Given
cv_step Given "An existing admin and a registered customer" $LINENO
get_admin_token
cv_http POST /api/auth/signup "{\"email\":\"promoted_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
NEW_USER_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
NEW_ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Admin marks the customer account as admin" $LINENO
cv_http PUT "/api/users/$NEW_USER_ID/admin" '{"is_admin":true}' -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Account is recorded as admin and can manage products while original admin keeps abilities" $LINENO
# Outcomes:
# 1. Marking succeeds with HTTP 200
# 2. Promoted user is recorded with is_admin true
# 3. Promoted user can create a product
# 4. Promoted user can change stock
# 5. Original admin keeps admin abilities
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1
PROMOTED_STATUS=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$PROMOTED_STATUS" = "true" ] || cv_fail "expected is_admin true got $PROMOTED_STATUS" $LINENO # 2

cv_http POST /api/products "{\"name\":\"PromotedProd-$SUFFIX\",\"price\":15.00,\"stock\":5}" 201 -H "Authorization: Bearer $NEW_ADMIN_TOKEN" # 3
PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http PUT "/api/products/$PROD_ID/stock" '{"stock":12}' 200 -H "Authorization: Bearer $NEW_ADMIN_TOKEN" # 4
NEW_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$NEW_STOCK" = "12" ] || cv_fail "expected stock 12 got $NEW_STOCK" $LINENO # 4

cv_http POST /api/products "{\"name\":\"OrigAdminProd-$SUFFIX\",\"price\":20.00,\"stock\":8}" 201 -H "Authorization: Bearer $ADMIN_TOKEN" # 5

# Cleanup
cv_step Cleanup "Log out users" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $NEW_ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_3"
