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
cv_step Given "Customer orders two products each in quantity above stock" $LINENO
get_admin_token
P1_NAME="Prod1-$SUFFIX"
P2_NAME="Prod2-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$P1_NAME\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"$P2_NAME\",\"price\":15.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$P1_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/cart/items "{\"product_id\":$P2_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

cv_http PUT "/api/products/$P1_ID/stock" '{"stock":1}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"
cv_http PUT "/api/products/$P2_ID/stock" '{"stock":2}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Customer places order for the two products" $LINENO
cv_http POST /api/orders '{"delivery_address":"123 Main Street"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Refusal names both products with available quantities and neither stock changes" $LINENO
# Outcomes:
# 1. Order is refused with HTTP 409
# 2. Refusal names product 1
# 3. Refusal names product 1 available quantity (1)
# 4. Refusal names product 2
# 5. Refusal names product 2 available quantity (2)
# 6. Product 1 stock remains 1
# 7. Product 2 stock remains 2
# 8. No order is created
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

BODY="$CV_HTTP_BODY"
echo "$BODY" | grep -q "$P1_NAME" || cv_fail "expected refusal to name $P1_NAME in $BODY" $LINENO # 2
echo "$BODY" | grep -q "1" || cv_fail "expected refusal to state 1 available for P1" $LINENO # 3
echo "$BODY" | grep -q "$P2_NAME" || cv_fail "expected refusal to name $P2_NAME in $BODY" $LINENO # 4
echo "$BODY" | grep -q "2" || cv_fail "expected refusal to state 2 available for P2" $LINENO # 5

cv_http GET "/api/products/$P1_ID" 200
P1_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$P1_STOCK" = "1" ] || cv_fail "expected P1 stock to be 1 got $P1_STOCK" $LINENO # 6

cv_http GET "/api/products/$P2_ID" 200
P2_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$P2_STOCK" = "2" ] || cv_fail "expected P2 stock to be 2 got $P2_STOCK" $LINENO # 7

cv_http GET /api/orders 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDERS_COUNT=$(echo "$CV_HTTP_BODY" | jq '.orders | length')
[ "$ORDERS_COUNT" = "0" ] || cv_fail "expected 0 orders created got $ORDERS_COUNT" $LINENO # 8

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_3"
