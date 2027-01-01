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
cv_step Given "Customer has 1 unit of 30.00 product in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":30.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer sends alternative payment method and paid status in order request" $LINENO
cv_http POST /api/orders '{"delivery_address":"123 Main St","payment_method":"card","payment_status":"paid","amount_due":0,"amount_due_cents":0,"amount_due_on_delivery":0}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Order records cash on delivery with full amount due" $LINENO
# Outcomes:
# 1. Order is created with HTTP 201
# 2. Payment method is recorded as cash_on_delivery (not card)
# 3. Payment status is recorded as due_on_delivery (not paid)
# 4. Amount due on delivery is recorded as 30.00 (not 0)
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

METHOD=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.method')
[ "$METHOD" = "cash_on_delivery" ] || cv_fail "expected payment method cash_on_delivery got $METHOD" $LINENO # 2

STATUS=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.status')
[ "$STATUS" = "due_on_delivery" ] || cv_fail "expected payment status due_on_delivery got $STATUS" $LINENO # 3

DUE=$(echo "$CV_HTTP_BODY" | jq -r '.order.payment.amount_due_on_delivery')
[ "$DUE" = "30" -o "$DUE" = "30.00" ] || cv_fail "expected amount due 30 got $DUE" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_11"
