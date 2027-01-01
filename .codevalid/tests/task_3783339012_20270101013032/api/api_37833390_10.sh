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
cv_step Given "Product has stock 2 and non-admin customer signs up" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":2}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to raise stock to 10 via PUT /api/products/:id/stock" $LINENO
cv_http PUT "/api/products/$PRODUCT_ID/stock" '{"stock":10}' -H "Authorization: Bearer $CUSTOMER_TOKEN"
PUT_STATUS=$CV_HTTP_STATUS

cv_http PATCH "/api/products/$PRODUCT_ID" '{"stock":10}' -H "Authorization: Bearer $CUSTOMER_TOKEN"
PATCH_STATUS=$CV_HTTP_STATUS

# Then
cv_step Then "Attempts are refused with 403, stock remains 2, and oversized cart quantity is refused" $LINENO
# Outcomes:
# 1. PUT stock is refused with HTTP 403
# 2. PATCH stock is refused with HTTP 403
# 3. Stock remains unchanged at 2
# 4. Attempting to add quantity 5 to cart is refused based on real stock (2)
[ "$PUT_STATUS" = "403" ] || cv_fail "expected HTTP 403 for PUT stock got $PUT_STATUS" $LINENO # 1
[ "$PATCH_STATUS" = "403" ] || cv_fail "expected HTTP 403 for PATCH stock got $PATCH_STATUS" $LINENO # 2

cv_http GET "/api/products/$PRODUCT_ID" 200
REAL_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$REAL_STOCK" = "2" ] || cv_fail "expected stock to remain 2 got $REAL_STOCK" $LINENO # 3

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":5}" -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 for oversized cart item got $CV_HTTP_STATUS" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_10"
