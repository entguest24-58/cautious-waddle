#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
TOKEN_A=""
TOKEN_B=""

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
cv_step Given "Customer A carts 4 units, then Customer B orders 3 units leaving 2 in stock" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"user_a_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/auth/signup "{\"email\":\"user_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":4}" 201 -H "Authorization: Bearer $TOKEN_A"
cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $TOKEN_B"

cv_http POST /api/orders '{"delivery_address":"Address B"}' 201 -H "Authorization: Bearer $TOKEN_B"

# When
cv_step When "Customer A attempts to place order for 4 units" $LINENO
cv_http POST /api/orders '{"delivery_address":"Address A"}' -H "Authorization: Bearer $TOKEN_A"

# Then
cv_step Then "Order is refused for missing quantity and stock remains unchanged at 2" $LINENO
# Outcomes:
# 1. Customer A's order is refused with HTTP 409
# 2. Refusal names the available quantity (2)
# 3. Product stock remains unchanged at 2
# 4. Customer A has 0 orders
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

echo "$CV_HTTP_BODY" | grep -q "2" || cv_fail "expected refusal to state 2 available in $CV_HTTP_BODY" $LINENO # 2

cv_http GET "/api/products/$PRODUCT_ID" 200
CURRENT_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$CURRENT_STOCK" = "2" ] || cv_fail "expected stock to be 2 got $CURRENT_STOCK" $LINENO # 3

cv_http GET /api/orders 200 -H "Authorization: Bearer $TOKEN_A"
ORDERS_LEN=$(echo "$CV_HTTP_BODY" | jq '.orders | length')
[ "$ORDERS_LEN" = "0" ] || cv_fail "expected 0 orders for A got $ORDERS_LEN" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_7"
