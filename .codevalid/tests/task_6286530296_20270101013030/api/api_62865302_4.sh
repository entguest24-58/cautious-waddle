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
cv_step Given "Customer has two products in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"P1-$SUFFIX\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"P2-$SUFFIX\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$P1_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"
cv_http POST /api/cart/items "{\"product_id\":$P2_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer removes P1 from the cart" $LINENO
cv_http DELETE "/api/cart/items/$P1_ID" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Cart contains only P2 and cart total excludes P1" $LINENO
# Outcomes:
# 1. Remove item request succeeds with HTTP 200
# 2. P1 is no longer in the cart
# 3. Cart contains only P2
# 4. Cart total equals P2 line total (40)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

P1_IN_CART=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P1_ID" '.cart.items[] | select(.product_id == $pid) | .product_id')
[ -z "$P1_IN_CART" ] || cv_fail "expected P1 to be removed from cart" $LINENO # 2

P2_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P2_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$P2_QTY" = "2" ] || cv_fail "expected P2 quantity 2 got $P2_QTY" $LINENO # 3

ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
[ "$ITEMS_LEN" = "1" ] || cv_fail "expected 1 item in cart got $ITEMS_LEN" $LINENO # 3

TOTAL=$(echo "$CV_HTTP_BODY" | jq -r '.cart.total')
[ "$TOTAL" = "40" ] || cv_fail "expected cart total 40 got $TOTAL" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_4"
