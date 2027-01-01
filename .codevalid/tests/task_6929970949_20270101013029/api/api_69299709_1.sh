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
cv_step When "Admin creates a product with valid name, price, and stock" $LINENO
PROD_NAME="Product-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":19.99,\"stock\":15}" -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Product is stored and returned with exact name, price, and stock quantity" $LINENO
# Outcomes:
# 1. Product creation succeeds with HTTP 201
# 2. Returned product has name matching input
# 3. Returned product has price 19.99
# 4. Returned product has stock 15
# 5. Product read back via GET /api/products/:id has exact name, price, and stock
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id // empty')
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in response" $LINENO # 1

RES_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
[ "$RES_NAME" = "$PROD_NAME" ] || cv_fail "expected name $PROD_NAME got $RES_NAME" $LINENO # 2

RES_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
[ "$RES_PRICE" = "19.99" ] || cv_fail "expected price 19.99 got $RES_PRICE" $LINENO # 3

RES_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$RES_STOCK" = "15" ] || cv_fail "expected stock 15 got $RES_STOCK" $LINENO # 4

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
STORED_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$STORED_NAME" = "$PROD_NAME" ] || cv_fail "expected stored name $PROD_NAME got $STORED_NAME" $LINENO # 5
[ "$STORED_PRICE" = "19.99" ] || cv_fail "expected stored price 19.99 got $STORED_PRICE" $LINENO # 5
[ "$STORED_STOCK" = "15" ] || cv_fail "expected stored stock 15 got $STORED_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_1"
