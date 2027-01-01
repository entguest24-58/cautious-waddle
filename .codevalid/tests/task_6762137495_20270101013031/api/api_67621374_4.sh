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
cv_step Given "Customer has 2 units of product in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":15.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer tries to place order without delivery address" $LINENO
cv_http POST /api/orders '{}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is refused, no order is created, cart and stock are unchanged" $LINENO
# Outcomes:
# 1. Request is refused with HTTP 400
# 2. No order is created for customer
# 3. Cart is unchanged and still has 2 units
# 4. Product stock remains unchanged at 10
[ "$CV_HTTP_STATUS" = "400" ] || cv_fail "expected HTTP 400 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/orders 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDERS_LEN=$(echo "$CV_HTTP_BODY" | jq '.orders | length')
[ "$ORDERS_LEN" = "0" ] || cv_fail "expected 0 orders got $ORDERS_LEN" $LINENO # 2

cv_http GET /api/cart 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
CART_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$CART_QTY" = "2" ] || cv_fail "expected cart quantity 2 got $CART_QTY" $LINENO # 3

cv_http GET "/api/products/$PRODUCT_ID" 200
STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$STOCK" = "10" ] || cv_fail "expected stock to remain 10 got $STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_4"
