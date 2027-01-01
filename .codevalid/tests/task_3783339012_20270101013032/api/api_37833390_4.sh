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
cv_step Given "Product has stock 4 and customer adds all 4 to cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":4}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":4}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer orders exactly the remaining stock of 4 units" $LINENO
cv_http POST /api/orders '{"delivery_address":"123 Main Street"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order succeeds and product stock is left at zero" $LINENO
# Outcomes:
# 1. Order succeeds with HTTP 201
# 2. Ordered quantity is 4
# 3. Product stock is now 0
# 4. Product availability is out_of_stock
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

ORDER_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.order.items[] | select(.product_id == $pid) | .quantity')
[ "$ORDER_QTY" = "4" ] || cv_fail "expected order quantity 4 got $ORDER_QTY" $LINENO # 2

cv_http GET "/api/products/$PRODUCT_ID" 200
REMAINING_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$REMAINING_STOCK" = "0" ] || cv_fail "expected remaining stock 0 got $REMAINING_STOCK" $LINENO # 3

AVAIL=$(echo "$CV_HTTP_BODY" | jq -r '.product.availability')
[ "$AVAIL" = "out_of_stock" ] || cv_fail "expected availability out_of_stock got $AVAIL" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_4"
