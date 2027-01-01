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
cv_step Given "Product has 5 in stock and customer has quantity 1 in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer sets cart quantity to exactly 5 (equal to current stock)" $LINENO
cv_http PATCH "/api/cart/items/$PRODUCT_ID" '{"quantity":5}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Change is accepted and cart shows quantity 5" $LINENO
# Outcomes:
# 1. Request is accepted with HTTP 200
# 2. Cart shows quantity 5 for that item
# 3. Item line total is 50 (10 * 5)
# 4. Cart total is 50
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$QTY" = "5" ] || cv_fail "expected quantity 5 got $QTY" $LINENO # 2

LINE_TOTAL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .line_total')
[ "$LINE_TOTAL" = "50" ] || cv_fail "expected line total 50 got $LINE_TOTAL" $LINENO # 3

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.cart.total')
[ "$TOTAL" = "50" ] || cv_fail "expected cart total 50 got $TOTAL" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_8"
