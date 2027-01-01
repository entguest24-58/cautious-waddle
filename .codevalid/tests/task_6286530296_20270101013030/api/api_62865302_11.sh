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
cv_step Given "Product has catalog price 50.00 and customer signs up" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":50.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer adds product and supplies a lower unit price of 1.00" $LINENO
cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":2,\"price\":1.00,\"unit_price\":1.00}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Supplied price is ignored, catalog price is used for line total and cart total" $LINENO
# Outcomes:
# 1. Request succeeds with HTTP 201
# 2. Supplied unit price is ignored and catalog price 50 is shown
# 3. Line total equals catalog price times quantity (100)
# 4. Cart total equals 100
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

UNIT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .unit_price')
[ "$UNIT_PRICE" = "50" ] || cv_fail "expected unit price 50 got $UNIT_PRICE" $LINENO # 2

LINE_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .line_total')
[ "$LINE_TOTAL" = "100" ] || cv_fail "expected line total 100 got $LINE_TOTAL" $LINENO # 3

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.cart.total')
[ "$TOTAL" = "100" ] || cv_fail "expected cart total 100 got $TOTAL" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_11"
