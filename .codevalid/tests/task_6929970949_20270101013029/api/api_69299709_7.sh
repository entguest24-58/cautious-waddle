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
cv_step Given "Admin creates a product with initial name, price, and stock" $LINENO
get_admin_token
ORIG_NAME="Orig-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$ORIG_NAME\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

# When
cv_step When "Admin changes product name, price, and stock quantity" $LINENO
NEW_NAME="Updated-$SUFFIX"
cv_http PATCH "/api/products/$PRODUCT_ID" "{\"name\":\"$NEW_NAME\",\"price\":25.50,\"stock\":12}" -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Product is updated and reading it returns new name, price, and stock" $LINENO
# Outcomes:
# 1. Update request succeeds with HTTP 200
# 2. Returned product has updated name
# 3. Returned product has updated price 25.5
# 4. Returned product has updated stock 12
# 5. GET /api/products/:id returns updated name, price, and stock
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

RES_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
[ "$RES_NAME" = "$NEW_NAME" ] || cv_fail "expected name $NEW_NAME got $RES_NAME" $LINENO # 2

RES_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
[ "$RES_PRICE" = "25.5" ] || cv_fail "expected price 25.5 got $RES_PRICE" $LINENO # 3

RES_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$RES_STOCK" = "12" ] || cv_fail "expected stock 12 got $RES_STOCK" $LINENO # 4

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
STORED_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$STORED_NAME" = "$NEW_NAME" ] || cv_fail "expected stored name $NEW_NAME got $STORED_NAME" $LINENO # 5
[ "$STORED_PRICE" = "25.5" ] || cv_fail "expected stored price 25.5 got $STORED_PRICE" $LINENO # 5
[ "$STORED_STOCK" = "12" ] || cv_fail "expected stored stock 12 got $STORED_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_7"
