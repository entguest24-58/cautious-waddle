#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN_1=""
ADMIN_TOKEN_2=""
USER_2_ID=""

get_admin_token() {
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    ADMIN_TOKEN_1=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/signup '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "201" ]; then
    ADMIN_TOKEN_1=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}' 200
  ADMIN_TOKEN_1=$(echo "$CV_HTTP_BODY" | jq -r '.token')
}

# Given
cv_step Given "Two different accounts marked as admin at the same time" $LINENO
get_admin_token

cv_http POST /api/auth/signup "{\"email\":\"admin2_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
USER_2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
ADMIN_TOKEN_2=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http PUT "/api/users/$USER_2_ID/admin" '{"is_admin":true}' 200 -H "Authorization: Bearer $ADMIN_TOKEN_1"

# When
cv_step When "Each admin creates a product and changes stock" $LINENO
cv_http POST /api/products "{\"name\":\"Prod1-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN_1"
PROD_1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')
cv_http PUT "/api/products/$PROD_1_ID/stock" '{"stock":15}' -H "Authorization: Bearer $ADMIN_TOKEN_1"
STOCK_1_STATUS="$CV_HTTP_STATUS"

cv_http POST /api/products "{\"name\":\"Prod2-$SUFFIX\",\"price\":20.00,\"stock\":8}" 201 -H "Authorization: Bearer $ADMIN_TOKEN_2"
PROD_2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')
cv_http PUT "/api/products/$PROD_2_ID/stock" '{"stock":24}' -H "Authorization: Bearer $ADMIN_TOKEN_2"
STOCK_2_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "Both admins successfully manage products and stock with changes saved" $LINENO
# Outcomes:
# 1. Admin 1 stock update succeeds with HTTP 200
# 2. Admin 2 stock update succeeds with HTTP 200
# 3. Product 1 has updated stock 15
# 4. Product 2 has updated stock 24
[ "$STOCK_1_STATUS" = "200" ] || cv_fail "expected Admin 1 stock update HTTP 200 got $STOCK_1_STATUS" $LINENO # 1
[ "$STOCK_2_STATUS" = "200" ] || cv_fail "expected Admin 2 stock update HTTP 200 got $STOCK_2_STATUS" $LINENO # 2

cv_http GET "/api/products/$PROD_1_ID" 200
PROD_1_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$PROD_1_STOCK" = "15" ] || cv_fail "expected Prod 1 stock 15 got $PROD_1_STOCK" $LINENO # 3

cv_http GET "/api/products/$PROD_2_ID" 200
PROD_2_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$PROD_2_STOCK" = "24" ] || cv_fail "expected Prod 2 stock 24 got $PROD_2_STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out admins" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN_1" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN_2" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_2"
