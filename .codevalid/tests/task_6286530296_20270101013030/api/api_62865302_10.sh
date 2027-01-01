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
cv_step Given "Customer A adds P1 to cart and customer B signs up" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"P1-$SUFFIX\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P1_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"P2-$SUFFIX\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
P2_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"user_a_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')
USER_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')

cv_http POST /api/cart/items "{\"product_id\":$P1_ID,\"quantity\":2}" 201 -H "Authorization: Bearer $TOKEN_A"

cv_http POST /api/auth/signup "{\"email\":\"user_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer B attempts to modify, remove, or add items to A's cart" $LINENO
cv_http PATCH "/api/cart/items/$P1_ID" '{"quantity":5}' -H "Authorization: Bearer $TOKEN_B"
PATCH_STATUS=$CV_HTTP_STATUS

cv_http DELETE "/api/cart/items/$P1_ID" -H "Authorization: Bearer $TOKEN_B"
DELETE_STATUS=$CV_HTTP_STATUS

cv_http POST /api/cart/items "{\"product_id\":$P2_ID,\"quantity\":1,\"user_id\":$USER_A_ID}" -H "Authorization: Bearer $TOKEN_B"
POST_STATUS=$CV_HTTP_STATUS

# Then
cv_step Then "Customer A's cart is unchanged after each attempt" $LINENO
# Outcomes:
# 1. Customer B's patch attempt is refused or does not affect A (404)
# 2. Customer B's delete attempt is refused or does not affect A (404)
# 3. Customer A's cart still has P1
# 4. Customer A's cart still has quantity 2 for P1
# 5. Customer A's cart does not contain P2
[ "$PATCH_STATUS" = "404" ] || [ "$PATCH_STATUS" = "403" ] || cv_fail "expected B patch refused got $PATCH_STATUS" $LINENO # 1
[ "$DELETE_STATUS" = "404" ] || [ "$DELETE_STATUS" = "403" ] || cv_fail "expected B delete refused got $DELETE_STATUS" $LINENO # 2

cv_http GET /api/cart 200 -H "Authorization: Bearer $TOKEN_A"

P1_QTY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P1_ID" '.cart.items[] | select(.product_id == $pid) | .quantity')
[ "$P1_QTY" = "2" ] || cv_fail "expected A's P1 quantity to be 2 got $P1_QTY" $LINENO # 3, 4

P2_IN_A=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$P2_ID" '.cart.items[] | select(.product_id == $pid) | .product_id')
[ -z "$P2_IN_A" ] || cv_fail "expected P2 not to be in A's cart" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customers" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_10"
