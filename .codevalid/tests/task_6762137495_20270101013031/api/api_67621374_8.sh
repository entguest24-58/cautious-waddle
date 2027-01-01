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
cv_step Given "Customer A places an order with delivery address" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_a_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_A_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_A_TOKEN"
SECRET_ADDR="Secret Address A $SUFFIX"
cv_http POST /api/orders "{\"delivery_address\":\"$SECRET_ADDR\"}" 201 -H "Authorization: Bearer $CUSTOMER_A_TOKEN"
ORDER_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.order.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_B_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer B asks for Customer A's order" $LINENO
cv_http GET "/api/orders/$ORDER_A_ID" -H "Authorization: Bearer $CUSTOMER_B_TOKEN"

# Then
cv_step Then "Order A details are not returned and B's list contains none of A's orders" $LINENO
# Outcomes:
# 1. Direct request for Customer A's order by Customer B is refused with 403 or 404
# 2. Response body does not expose Customer A's order details or delivery address
# 3. Customer B's order list does not contain Customer A's order ID
# 4. Customer B's order list does not contain Customer A's delivery address
[ "$CV_HTTP_STATUS" = "403" ] || [ "$CV_HTTP_STATUS" = "404" ] || cv_fail "expected HTTP 403 or 404 got $CV_HTTP_STATUS" $LINENO # 1

echo "$CV_HTTP_BODY" | grep -Fq "$SECRET_ADDR" && cv_fail "Customer A secret address leaked in response body" $LINENO || true # 2

cv_http GET /api/orders 200 -H "Authorization: Bearer $CUSTOMER_B_TOKEN"
O_IDS=$(echo "$CV_HTTP_BODY" | jq -r --argjson aid "$ORDER_A_ID" '[.orders[] | select(.id == $aid)] | length')
[ "$O_IDS" = "0" ] || cv_fail "Customer B order list contains Customer A order" $LINENO # 3

echo "$CV_HTTP_BODY" | grep -Fq "$SECRET_ADDR" && cv_fail "Customer A secret address found in Customer B order list" $LINENO || true # 4

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_A_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_B_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_8"
