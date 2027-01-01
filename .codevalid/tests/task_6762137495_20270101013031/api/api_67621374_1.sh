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
cv_step Given "Customer has two different products in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"ProdA-$SUFFIX\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"ProdB-$SUFFIX\",\"price\":15.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_B_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PROD_A_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/cart/items "{\"product_id\":$PROD_B_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer places cash on delivery order giving delivery address" $LINENO
cv_http POST /api/orders '{"delivery_address":"456 Elm Street"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order records items, quantities, prices, total, address, and cash on delivery" $LINENO
# Outcomes:
# 1. Order is created with HTTP 201
# 2. Order contains both products with their ordered quantities (2 and 1)
# 3. Order items record unit prices at time of ordering (10.00 and 15.00)
# 4. Order items record correct line totals (20.00 and 15.00)
# 5. Order total is 35.00
# 6. Delivery address is 456 Elm Street
# 7. Payment method is cash_on_delivery
# 8. Amount due on delivery is 35.00 with payment status due_on_delivery
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

ITEM_A_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_A_ID" '.order.items[] | select(.product_id == $pid) | .quantity')
ITEM_B_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_B_ID" '.order.items[] | select(.product_id == $pid) | .quantity')
[ "$ITEM_A_QTY" = "2" ] && [ "$ITEM_B_QTY" = "1" ] || cv_fail "expected quantities 2 and 1 got $ITEM_A_QTY and $ITEM_B_QTY" $LINENO # 2

ITEM_A_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_A_ID" '.order.items[] | select(.product_id == $pid) | .unit_price')
ITEM_B_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_B_ID" '.order.items[] | select(.product_id == $pid) | .unit_price')
[ "$ITEM_A_PRICE" = "10" ] || [ "$ITEM_A_PRICE" = "10.00" ] || cv_fail "expected Prod A unit price 10 got $ITEM_A_PRICE" $LINENO # 3
[ "$ITEM_B_PRICE" = "15" ] || [ "$ITEM_B_PRICE" = "15.00" ] || cv_fail "expected Prod B unit price 15 got $ITEM_B_PRICE" $LINENO # 3

ITEM_A_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_A_ID" '.order.items[] | select(.product_id == $pid) | .line_total')
ITEM_B_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_B_ID" '.order.items[] | select(.product_id == $pid) | .line_total')
[ "$ITEM_A_TOTAL" = "20" ] || [ "$ITEM_A_TOTAL" = "20.00" ] || cv_fail "expected Prod A line total 20 got $ITEM_A_TOTAL" $LINENO # 4
[ "$ITEM_B_TOTAL" = "15" ] || [ "$ITEM_B_TOTAL" = "15.00" ] || cv_fail "expected Prod B line total 15 got $ITEM_B_TOTAL" $LINENO # 4

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.order.total')
[ "$TOTAL" = "35" ] || [ "$TOTAL" = "35.00" ] || cv_fail "expected total 35 got $TOTAL" $LINENO # 5

ADDRESS=$(echo "$CV_HTTP_BODY" | jq -r '.order.delivery_address')
[ "$ADDRESS" = "456 Elm Street" ] || cv_fail "expected address 456 Elm Street got $ADDRESS" $LINENO # 6

PAY_METHOD=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.method')
[ "$PAY_METHOD" = "cash_on_delivery" ] || cv_fail "expected payment method cash_on_delivery got $PAY_METHOD" $LINENO # 7

DUE=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.amount_due_on_delivery')
PAY_STATUS=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.status')
[ "$DUE" = "35" ] || [ "$DUE" = "35.00" ] || cv_fail "expected amount due 35 got $DUE" $LINENO # 8
[ "$PAY_STATUS" = "due_on_delivery" ] || cv_fail "expected payment status due_on_delivery got $PAY_STATUS" $LINENO # 8

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_1"
