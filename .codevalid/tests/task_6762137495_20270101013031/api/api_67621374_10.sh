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
cv_step Given "Customer has 2 units of 50.00 product in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":50.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer sends lower item prices and lower total in order request" $LINENO
cv_http POST /api/orders "{\"delivery_address\":\"123 Main St\",\"total\":1.00,\"total_cents\":100,\"items\":[{\"product_id\":$PRODUCT_ID,\"price\":1.00,\"unit_price\":1.00,\"line_total\":1.00}]}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order records catalog prices and total, ignoring customer-sent values" $LINENO
# Outcomes:
# 1. Order is created with HTTP 201
# 2. Order records the catalog unit price of 50.00 (not 1.00)
# 3. Order records the line total of 100.00 (not 1.00)
# 4. Order records the total of 100.00 (not 1.00)
# 5. Amount due on delivery is 100.00 (not 1.00)
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

UNIT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.order.items[] | select(.product_id == $pid) | .unit_price')
[ "$UNIT_PRICE" = "50" -o "$UNIT_PRICE" = "50.00" ] || cv_fail "expected unit price 50 got $UNIT_PRICE" $LINENO # 2

LINE_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.order.items[] | select(.product_id == $pid) | .line_total')
[ "$LINE_TOTAL" = "100" -o "$LINE_TOTAL" = "100.00" ] || cv_fail "expected line total 100 got $LINE_TOTAL" $LINENO # 3

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.order.total')
[ "$TOTAL" = "100" -o "$TOTAL" = "100.00" ] || cv_fail "expected total 100 got $TOTAL" $LINENO # 4

DUE=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.amount_due_on_delivery')
[ "$DUE" = "100" -o "$DUE" = "100.00" ] || cv_fail "expected amount due 100 got $DUE" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_10"
