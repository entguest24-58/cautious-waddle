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
cv_step Given "Product exists with original name and price 50.00" $LINENO
get_admin_token
ORIGINAL_NAME="Original-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$ORIGINAL_NAME\",\"price\":50.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to change product name and price" $LINENO
cv_http PATCH "/api/products/$PRODUCT_ID" "{\"name\":\"Hacked-$SUFFIX\",\"price\":1.00}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Update is refused with 403 and product details remain unchanged" $LINENO
# Outcomes:
# 1. Update attempt is refused with HTTP 403 Forbidden
# 2. Product name remains unchanged as Original-$SUFFIX
# 3. Product price remains unchanged as 50.00 on next catalog load
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET "/api/products/$PRODUCT_ID" 200
PROD_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
PROD_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')

[ "$PROD_NAME" = "$ORIGINAL_NAME" ] || cv_fail "expected product name $ORIGINAL_NAME got $PROD_NAME" $LINENO # 2
[ "$PROD_PRICE" = "50" -o "$PROD_PRICE" = "50.00" ] || cv_fail "expected product price 50 got $PROD_PRICE" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_9"
