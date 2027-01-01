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
cv_step Given "Customer orders a product priced at 20" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/orders '{"delivery_address":"321 Pine St"}' 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ORDER_ID=$(echo "$CV_HTTP_BODY" | jq -r '.order.id')

# When
cv_step When "Admin changes product price to 25" $LINENO
cv_http PATCH "/api/products/$PRODUCT_ID" '{"price":25.00}' -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Order still records original item price 20 and total 20" $LINENO
# Outcomes:
# 1. Admin price change succeeded with HTTP 200 and product price updated to 25.00
# 2. Customer order still records the original item unit price of 20.00
# 3. Customer order still records the original order total of 20.00
# 4. Customer order still records amount due on delivery of 20.00
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1
NEW_PROD_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
[ "$NEW_PROD_PRICE" = "25" -o "$NEW_PROD_PRICE" = "25.00" ] || cv_fail "expected product price 25 got $NEW_PROD_PRICE" $LINENO # 1

cv_http GET "/api/orders/$ORDER_ID" 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
SAVED_UNIT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.order.items[] | select(.product_id == $pid) | .unit_price')
SAVED_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.order.total')
SAVED_DUE=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.amount_due_on_delivery')

[ "$SAVED_UNIT_PRICE" = "20" -o "$SAVED_UNIT_PRICE" = "20.00" ] || cv_fail "expected order unit price 20 got $SAVED_UNIT_PRICE" $LINENO # 2
[ "$SAVED_TOTAL" = "20" -o "$SAVED_TOTAL" = "20.00" ] || cv_fail "expected order total 20 got $SAVED_TOTAL" $LINENO # 3
[ "$SAVED_DUE" = "20" -o "$SAVED_DUE" = "20.00" ] || cv_fail "expected amount due on delivery 20 got $SAVED_DUE" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_7"
