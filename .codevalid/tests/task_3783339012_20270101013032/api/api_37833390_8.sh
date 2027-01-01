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
cv_step Given "Customer has 3 items in cart, one of which has stock lowered below cart quantity" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"P1-$SUFFIX\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"P2-$SUFFIX\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"P3-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P3_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$P1_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/cart/items "{\"product_id\":$P2_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/cart/items "{\"product_id\":$P3_ID,\"quantity\":4}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

cv_http PUT "/api/products/$P3_ID/stock" '{"stock":2}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Customer attempts to place the multi-item order" $LINENO
cv_http POST /api/orders '{"delivery_address":"123 Main Street"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order is refused, no order is created, and no stock is deducted from any product" $LINENO
# Outcomes:
# 1. Order is refused with HTTP 409
# 2. No order is created
# 3. Product 1 stock remains 10
# 4. Product 2 stock remains 10
# 5. Product 3 stock remains 2
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/orders 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDERS_LEN=$(echo "$CV_HTTP_BODY" | jq '.orders | length')
[ "$ORDERS_LEN" = "0" ] || cv_fail "expected 0 orders created got $ORDERS_LEN" $LINENO # 2

cv_http GET "/api/products/$P1_ID" 200
P1_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$P1_STOCK" = "10" ] || cv_fail "expected P1 stock to be 10 got $P1_STOCK" $LINENO # 3

cv_http GET "/api/products/$P2_ID" 200
P2_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$P2_STOCK" = "10" ] || cv_fail "expected P2 stock to be 10 got $P2_STOCK" $LINENO # 4

cv_http GET "/api/products/$P3_ID" 200
P3_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$P3_STOCK" = "2" ] || cv_fail "expected P3 stock to be 2 got $P3_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_8"
