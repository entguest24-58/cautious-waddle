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
cv_step Given "Admin creates a product and customer signs up" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":15.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer adds product with quantity 1 to their cart" $LINENO
cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Cart contains the product with quantity 1" $LINENO
# Outcomes:
# 1. Request succeeds with HTTP 201
# 2. Cart contains the added product
# 3. Quantity is 1
# 4. Item unit price is 15
# 5. Item line total is 15
# 6. Cart total is 15
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

ITEM_COUNT=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
[ "$ITEM_COUNT" -ge 1 ] || cv_fail "expected cart to have items got $ITEM_COUNT" $LINENO # 2

ITEM_PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .product_id')
[ "$ITEM_PROD_ID" = "$PRODUCT_ID" ] || cv_fail "expected product $PRODUCT_ID in cart got $ITEM_PROD_ID" $LINENO # 2

QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$QTY" = "1" ] || cv_fail "expected quantity 1 got $QTY" $LINENO # 3

UNIT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .unit_price')
[ "$UNIT_PRICE" = "15" ] || cv_fail "expected unit price 15 got $UNIT_PRICE" $LINENO # 4

LINE_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .line_total')
[ "$LINE_TOTAL" = "15" ] || cv_fail "expected line total 15 got $LINE_TOTAL" $LINENO # 5

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.cart.total')
[ "$TOTAL" = "15" ] || cv_fail "expected cart total 15 got $TOTAL" $LINENO # 6

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_1"
