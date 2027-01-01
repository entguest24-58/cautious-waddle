#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
PRODUCT_ID=""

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
cv_step Given "Signed-in admin user" $LINENO
get_admin_token

# When
cv_step When "Admin creates a new product and changes its stock" $LINENO
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":12.50,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')
CREATE_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
CREATE_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')

cv_http PUT "/api/products/$PRODUCT_ID/stock" '{"stock":25}' -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Product is stored with given details and stock change is saved" $LINENO
# Outcomes:
# 1. Product was created with HTTP 201
# 2. Product name and price match input
# 3. Stock update returns HTTP 200 with stock 25
# 4. GET /api/products/:id confirms stock is 25
[ -n "$PRODUCT_ID" ] && [ "$PRODUCT_ID" != "null" ] || cv_fail "expected product id" $LINENO # 1
[ "$CREATE_NAME" = "Product-$SUFFIX" ] || cv_fail "expected name Product-$SUFFIX got $CREATE_NAME" $LINENO # 2
[ "$CREATE_PRICE" = "12.5" ] || cv_fail "expected price 12.5 got $CREATE_PRICE" $LINENO # 2

[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 on stock update got $CV_HTTP_STATUS" $LINENO # 3
UPDATED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$UPDATED_STOCK" = "25" ] || cv_fail "expected stock 25 got $UPDATED_STOCK" $LINENO # 3

cv_http GET "/api/products/$PRODUCT_ID" 200
SAVED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$SAVED_STOCK" = "25" ] || cv_fail "expected saved stock 25 got $SAVED_STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_1"
