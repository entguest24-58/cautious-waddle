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
cv_step Given "Customer has product in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":25.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer places order giving only a delivery address" $LINENO
cv_http POST /api/orders '{"delivery_address":"100 Oak Ave"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order is accepted and cash on delivery is the only payment method" $LINENO
# Outcomes:
# 1. Order is accepted with HTTP 201 without requiring card or online payment details
# 2. Order records cash_on_delivery as payment method
# 3. Cash on delivery is the only payment method offered by /api/payment-methods
# 4. Amount due on delivery matches order total
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

METHOD=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.method')
[ "$METHOD" = "cash_on_delivery" ] || cv_fail "expected payment method cash_on_delivery got $METHOD" $LINENO # 2

DUE=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.amount_due_on_delivery')
TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.order.total')
[ "$DUE" = "$TOTAL" ] && [ "$TOTAL" = "25" -o "$TOTAL" = "25.00" ] || cv_fail "expected amount due to equal total (25) got due=$DUE total=$TOTAL" $LINENO # 4

cv_http GET /api/payment-methods 200
METHODS_COUNT=$(echo "$CV_HTTP_BODY" | jq '.payment_methods | length')
ONLY_METHOD=$(echo "$CV_HTTP_BODY" | jq -r '.payment_methods[0].id')
[ "$METHODS_COUNT" = "1" ] || cv_fail "expected exactly 1 payment method got $METHODS_COUNT" $LINENO # 3
[ "$ONLY_METHOD" = "cash_on_delivery" ] || cv_fail "expected only payment method to be cash_on_delivery got $ONLY_METHOD" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_5"
