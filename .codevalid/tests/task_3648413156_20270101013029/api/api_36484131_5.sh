#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
CUSTOMER_TOKEN=""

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
cv_step Given "Product has price 12.00, customer sees it, and admin updates price to 19.00" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"PriceProd-$SUFFIX\",\"price\":12.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http GET /api/products 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
INITIAL_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.products[] | select(.id == $pid) | .price')
[ "$INITIAL_PRICE" = "12" -o "$INITIAL_PRICE" = "12.00" ] || cv_fail "expected initial price 12 got $INITIAL_PRICE" $LINENO

cv_http PATCH "/api/products/$PRODUCT_ID" '{"price":19.00}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Customer loads the catalog again" $LINENO
cv_http GET /api/products -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "New price 19.00 is returned and old price 12.00 is no longer shown" $LINENO
# Outcomes:
# 1. Catalog returns HTTP 200
# 2. Product is returned with the new price 19.00
# 3. Product's old price 12.00 is no longer shown for this product
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

CURRENT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.products[] | select(.id == $pid) | .price')
[ "$CURRENT_PRICE" = "19" -o "$CURRENT_PRICE" = "19.00" ] || cv_fail "expected updated price 19 got $CURRENT_PRICE" $LINENO # 2

[ "$CURRENT_PRICE" != "12" ] && [ "$CURRENT_PRICE" != "12.00" ] || cv_fail "old price 12 still shown" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_5"
