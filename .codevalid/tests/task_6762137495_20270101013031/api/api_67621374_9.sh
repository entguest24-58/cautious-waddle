#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
CUSTOMER_A_TOKEN=""
CUSTOMER_B_TOKEN=""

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
cv_step Given "Customer A puts 3 units in cart and Customer B has empty cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":15.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_a_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_A_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
CUSTOMER_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_A_TOKEN"

cv_http POST /api/auth/signup "{\"email\":\"cust_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_B_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer B tries to place order targeting Customer A cart" $LINENO
cv_http POST /api/orders "{\"delivery_address\":\"Address B\",\"user_id\":$CUSTOMER_A_ID,\"cart_user_id\":$CUSTOMER_A_ID}" -H "Authorization: Bearer $CUSTOMER_B_TOKEN"

# Then
cv_step Then "Order is refused, A cart retains items, and stock is unchanged" $LINENO
# Outcomes:
# 1. Order placement attempt by Customer B is refused with 400
# 2. No order is created for Customer B
# 3. Customer A's cart retains its 3 items
# 4. Product stock remains unchanged at 10
[ "$CV_HTTP_STATUS" = "400" ] || cv_fail "expected HTTP 400 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/orders 200 -H "Authorization: Bearer $CUSTOMER_B_TOKEN"
B_ORDERS_LEN=$(echo "$CV_HTTP_BODY" | jq '.orders | length')
[ "$B_ORDERS_LEN" = "0" ] || cv_fail "expected Customer B to have 0 orders got $B_ORDERS_LEN" $LINENO # 2

cv_http GET /api/cart 200 -H "Authorization: Bearer $CUSTOMER_A_TOKEN"
A_CART_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$A_CART_QTY" = "3" ] || cv_fail "expected Customer A cart to keep 3 items got $A_CART_QTY" $LINENO # 3

cv_http GET "/api/products/$PRODUCT_ID" 200
STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$STOCK" = "10" ] || cv_fail "expected stock to remain 10 got $STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_A_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_B_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_9"
