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
cv_step Given "Customer has placed two separate orders" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"ProdA-$SUFFIX\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"ProdB-$SUFFIX\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_B_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PROD_A_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/orders '{"delivery_address":"Address 1"}' 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDER_1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.order.id')

cv_http POST /api/cart/items "{\"product_id\":$PROD_B_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/orders '{"delivery_address":"Address 2"}' 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDER_2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.order.id')

# When
cv_step When "Customer asks for their orders" $LINENO
cv_http GET /api/orders -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Both orders are returned with items, total, address, and payment method" $LINENO
# Outcomes:
# 1. Returns HTTP 200 with orders list
# 2. Both placed orders are present in the list
# 3. Order 1 contains its items, total (10), delivery address (Address 1) and payment method (cash_on_delivery)
# 4. Order 2 contains its items, total (20), delivery address (Address 2) and payment method (cash_on_delivery)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

O1_PRESENT=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_1_ID" '.orders[] | select(.id == $oid) | .id')
O2_PRESENT=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_2_ID" '.orders[] | select(.id == $oid) | .id')
[ "$O1_PRESENT" = "$ORDER_1_ID" ] && [ "$O2_PRESENT" = "$ORDER_2_ID" ] || cv_fail "expected both orders present got O1=$O1_PRESENT O2=$O2_PRESENT" $LINENO # 2

O1_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_1_ID" '.orders[] | select(.id == $oid) | .total')
O1_ADDR=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_1_ID" '.orders[] | select(.id == $oid) | .delivery_address')
O1_METH=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_1_ID" '.orders[] | select(.id == $oid) | .payment.method')
O1_ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq --argjson oid "$ORDER_1_ID" '[.orders[] | select(.id == $oid) | .items[]] | length')
[ "$O1_TOTAL" = "10" -o "$O1_TOTAL" = "10.00" ] || cv_fail "expected O1 total 10 got $O1_TOTAL" $LINENO # 3
[ "$O1_ADDR" = "Address 1" ] || cv_fail "expected O1 address Address 1 got $O1_ADDR" $LINENO # 3
[ "$O1_METH" = "cash_on_delivery" ] || cv_fail "expected O1 payment method cash_on_delivery got $O1_METH" $LINENO # 3
[ "$O1_ITEMS_LEN" -ge 1 ] || cv_fail "expected O1 items length >= 1 got $O1_ITEMS_LEN" $LINENO # 3

O2_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_2_ID" '.orders[] | select(.id == $oid) | .total')
O2_ADDR=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_2_ID" '.orders[] | select(.id == $oid) | .delivery_address')
O2_METH=$(echo "$CV_HTTP_BODY" | jq -r --argjson oid "$ORDER_2_ID" '.orders[] | select(.id == $oid) | .payment.method')
O2_ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq --argjson oid "$ORDER_2_ID" '[.orders[] | select(.id == $oid) | .items[]] | length')
[ "$O2_TOTAL" = "20" -o "$O2_TOTAL" = "20.00" ] || cv_fail "expected O2 total 20 got $O2_TOTAL" $LINENO # 4
[ "$O2_ADDR" = "Address 2" ] || cv_fail "expected O2 address Address 2 got $O2_ADDR" $LINENO # 4
[ "$O2_METH" = "cash_on_delivery" ] || cv_fail "expected O2 payment method cash_on_delivery got $O2_METH" $LINENO # 4
[ "$O2_ITEMS_LEN" -ge 1 ] || cv_fail "expected O2 items length >= 1 got $O2_ITEMS_LEN" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_6"
