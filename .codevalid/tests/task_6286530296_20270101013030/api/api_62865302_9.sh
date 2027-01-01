#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
TOKEN_A=""
TOKEN_B=""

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
cv_step Given "Customer A adds product to cart and customer B signs up with empty cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":25.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"user_a_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')
USER_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $TOKEN_A"

cv_http POST /api/auth/signup "{\"email\":\"user_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer B attempts to view cart" $LINENO
cv_http GET "/api/cart?user_id=$USER_A_ID" -H "Authorization: Bearer $TOKEN_B"

# Then
cv_step Then "None of customer A's cart contents are returned to B" $LINENO
# Outcomes:
# 1. Request returns HTTP 200 for B's own cart
# 2. None of customer A's items are returned to B
# 3. Product is not in B's cart (item length is 0)
# 4. Customer A's cart remains intact with product and quantity 2
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

B_ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
[ "$B_ITEMS_LEN" = "0" ] || cv_fail "expected B's cart to have 0 items got $B_ITEMS_LEN" $LINENO # 2

B_HAS_PROD=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .product_id')
[ -z "$B_HAS_PROD" ] || cv_fail "expected product not in B's cart" $LINENO # 3

cv_http GET /api/cart 200 -H "Authorization: Bearer $TOKEN_A"
A_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$A_QTY" = "2" ] || cv_fail "expected A's cart quantity to remain 2 got $A_QTY" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_9"
