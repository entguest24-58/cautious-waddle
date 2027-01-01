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
cv_step Given "Product added to cart at price 15, then catalog price updated to 25" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":15.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

cv_http PATCH "/api/products/$PRODUCT_ID" '{"price":25.00}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Customer views the cart" $LINENO
cv_http GET /api/cart -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Cart shows new catalog price, recalculated line total and cart total" $LINENO
# Outcomes:
# 1. Request succeeds with HTTP 200
# 2. Cart item unit price reflects the updated catalog price (25)
# 3. Cart item quantity remains unchanged (3)
# 4. Cart item line total equals new catalog price times quantity (75)
# 5. Cart total reflects updated line total (75)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

UNIT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .unit_price')
[ "$UNIT_PRICE" = "25" ] || cv_fail "expected unit price 25 got $UNIT_PRICE" $LINENO # 2

QUANTITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$QUANTITY" = "3" ] || cv_fail "expected quantity 3 got $QUANTITY" $LINENO # 3

LINE_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .line_total')
[ "$LINE_TOTAL" = "75" ] || cv_fail "expected line total 75 got $LINE_TOTAL" $LINENO # 4

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.cart.total')
[ "$TOTAL" = "75" ] || cv_fail "expected cart total 75 got $TOTAL" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_12"
