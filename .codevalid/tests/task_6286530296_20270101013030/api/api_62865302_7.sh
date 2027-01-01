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
cv_step Given "Product has 2 in stock and customer has empty cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":2}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to add product to cart with quantity 3" $LINENO
cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is refused, customer is told 2 are available, and product is not added" $LINENO
# Outcomes:
# 1. Request is refused with HTTP 409
# 2. Customer is told that 2 are available
# 3. Product is not added to the cart
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

HAS_AVAILABLE=$(echo "$CV_HTTP_BODY" | jq -r '.error.available // .error.message')
echo "$HAS_AVAILABLE" | grep -q "2" || cv_fail "expected refusal to state 2 available got $CV_HTTP_BODY" $LINENO # 2

cv_http GET /api/cart 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
[ "$ITEMS_LEN" = "0" ] || cv_fail "expected 0 items in cart got $ITEMS_LEN" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_7"
