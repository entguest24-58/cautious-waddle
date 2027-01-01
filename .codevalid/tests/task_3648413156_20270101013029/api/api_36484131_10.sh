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
cv_step Given "Product exists with stock zero" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"ZeroStock-$SUFFIX\",\"price\":20.00,\"stock\":0}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to set product stock to positive amount" $LINENO
cv_http PUT "/api/products/$PRODUCT_ID/stock" '{"stock":10}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Stock update is refused with 403, stock stays 0, and item cannot be carted" $LINENO
# Outcomes:
# 1. Stock update attempt is refused with HTTP 403 Forbidden
# 2. Product stock remains unchanged at 0
# 3. Product is still shown as out of stock (available=false, availability=out_of_stock)
# 4. Product still cannot be added to cart (POST /api/cart/items returns 409)
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET "/api/products/$PRODUCT_ID" 200
CURRENT_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
AVAIL=$(echo "$CV_HTTP_BODY" | jq -r '.product.available')
AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r '.product.availability')

[ "$CURRENT_STOCK" = "0" ] || cv_fail "expected stock to remain 0 got $CURRENT_STOCK" $LINENO # 2
[ "$AVAIL" = "false" ] && [ "$AVAILABILITY" = "out_of_stock" ] || cv_fail "expected out of stock got available=$AVAIL availability=$AVAILABILITY" $LINENO # 3

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected cart addition to be refused with 409 got $CV_HTTP_STATUS" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_10"
