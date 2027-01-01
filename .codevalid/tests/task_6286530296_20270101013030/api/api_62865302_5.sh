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
cv_step Given "Customer has two different products with different quantities in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"P1-$SUFFIX\",\"price\":12.50,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"P2-$SUFFIX\",\"price\":7.25,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$P1_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/cart/items "{\"product_id\":$P2_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer views the cart" $LINENO
cv_http GET /api/cart -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Cart shows each item unit price, quantity, line total and cart total" $LINENO
# Outcomes:
# 1. Request succeeds with HTTP 200
# 2. P1 shows unit price 12.5 and quantity 2
# 3. P1 line total equals 25 (12.5 * 2)
# 4. P2 shows unit price 7.25 and quantity 3
# 5. P2 line total equals 21.75 (7.25 * 3)
# 6. Cart total equals 46.75 (25 + 21.75)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

P1_UNIT=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P1_ID" '.cart.items[] | select(.product_id == $pid) | .unit_price')
[ "$P1_UNIT" = "12.5" ] || cv_fail "expected P1 unit price 12.5 got $P1_UNIT" $LINENO # 2

P1_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P1_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$P1_QTY" = "2" ] || cv_fail "expected P1 quantity 2 got $P1_QTY" $LINENO # 2

P1_LINE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P1_ID" '.cart.items[] | select(.product_id == $pid) | .line_total')
[ "$P1_LINE" = "25" ] || cv_fail "expected P1 line total 25 got $P1_LINE" $LINENO # 3

P2_UNIT=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P2_ID" '.cart.items[] | select(.product_id == $pid) | .unit_price')
[ "$P2_UNIT" = "7.25" ] || cv_fail "expected P2 unit price 7.25 got $P2_UNIT" $LINENO # 4

P2_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P2_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$P2_QTY" = "3" ] || cv_fail "expected P2 quantity 3 got $P2_QTY" $LINENO # 4

P2_LINE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P2_ID" '.cart.items[] | select(.product_id == $pid) | .line_total')
[ "$P2_LINE" = "21.75" ] || cv_fail "expected P2 line total 21.75 got $P2_LINE" $LINENO # 5

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.cart.total')
[ "$TOTAL" = "46.75" ] || cv_fail "expected cart total 46.75 got $TOTAL" $LINENO # 6

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_5"
