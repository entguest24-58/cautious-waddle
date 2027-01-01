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
cv_step Given "Product has zero stock" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"ZeroCart-$SUFFIX\",\"price\":25.00,\"stock\":0}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
ZERO_PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to add zero-stock product to cart" $LINENO
cv_http POST /api/cart/items "{\"product_id\":$ZERO_PROD_ID,\"quantity\":1}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is refused with 409 and cart remains unchanged" $LINENO
# Outcomes:
# 1. Request is refused with HTTP 409 (out_of_stock)
# 2. Zero-stock product is not added to the cart
# 3. Cart remains unchanged (does not contain zero-stock product)
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/cart 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ITEMS_WITH_ZERO=$(echo "$CV_HTTP_BODY" | jq --argjson pid "$ZERO_PROD_ID" '[.cart.items[] | select(.product_id == $pid)] | length')
[ "$ITEMS_WITH_ZERO" = "0" ] || cv_fail "expected 0 items with product id $ZERO_PROD_ID in cart got $ITEMS_WITH_ZERO" $LINENO # 2

TOTAL_ITEMS=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
[ "$TOTAL_ITEMS" = "0" ] || cv_fail "expected empty cart got length $TOTAL_ITEMS" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_7"
