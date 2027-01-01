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
cv_step Given "Product has stock 8, customer carts 5, and admin lowers stock to 3" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":8}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":5}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

cv_http PUT "/api/products/$PRODUCT_ID/stock" '{"stock":3}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Customer places order for 5 units" $LINENO
cv_http POST /api/orders '{"delivery_address":"123 Main Street"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order is refused, names new available quantity (3), and stock stays at 3" $LINENO
# Outcomes:
# 1. Order is refused with HTTP 409
# 2. Refusal names the new available quantity (3)
# 3. Product stock stays at 3
# 4. No order is created
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

echo "$CV_HTTP_BODY" | grep -q "3" || cv_fail "expected refusal to state 3 available in $CV_HTTP_BODY" $LINENO # 2

cv_http GET "/api/products/$PRODUCT_ID" 200
CURRENT_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$CURRENT_STOCK" = "3" ] || cv_fail "expected stock to stay at 3 got $CURRENT_STOCK" $LINENO # 3

cv_http GET /api/orders 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDERS_LEN=$(echo "$CV_HTTP_BODY" | jq '.orders | length')
[ "$ORDERS_LEN" = "0" ] || cv_fail "expected 0 orders created got $ORDERS_LEN" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_9"
