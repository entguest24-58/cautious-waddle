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
cv_step Given "Admin creates a product and customer signs up with empty cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to add product with quantity 0" $LINENO
cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":0}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is refused and cart remains unchanged" $LINENO
# Outcomes:
# 1. Request is refused with HTTP 400
# 2. Cart is unchanged and contains 0 items
[ "$CV_HTTP_STATUS" = "400" ] || cv_fail "expected HTTP 400 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/cart 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
[ "$ITEMS_LEN" = "0" ] || cv_fail "expected 0 items in cart got $ITEMS_LEN" $LINENO # 2

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_62865302_2"
