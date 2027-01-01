#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
PRODUCT_ID=""
PROD_NAME="ZeroProd-$SUFFIX"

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
cv_step When "Admin creates a product with zero price and zero stock" $LINENO
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":0,\"stock\":0}" -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Product is created with zero price and zero stock" $LINENO
# Outcomes:
# 1. Product creation succeeds with HTTP 201
# 2. Returned product has name matching input
# 3. Returned product has price 0
# 4. Returned product has stock 0
# 5. Product read back via GET /api/products/:id has price 0 and stock 0
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id // empty')
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in response" $LINENO # 1

RES_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
[ "$RES_NAME" = "$PROD_NAME" ] || cv_fail "expected name $PROD_NAME got $RES_NAME" $LINENO # 2

RES_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
[ "$RES_PRICE" = "0" ] || cv_fail "expected price 0 got $RES_PRICE" $LINENO # 3

RES_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$RES_STOCK" = "0" ] || cv_fail "expected stock 0 got $RES_STOCK" $LINENO # 4

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$STORED_PRICE" = "0" ] || cv_fail "expected stored price 0 got $STORED_PRICE" $LINENO # 5
[ "$STORED_STOCK" = "0" ] || cv_fail "expected stored stock 0 got $STORED_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_6"
