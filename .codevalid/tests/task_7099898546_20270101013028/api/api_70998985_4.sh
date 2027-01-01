#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
CUSTOMER_TOKEN=""
PROD_NAME="Browse-$SUFFIX"
PROD_ID=""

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
cv_step Given "Product exists and a signed-in customer is not admin" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":9.99,\"stock\":50}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Signed-in customer views product list and details" $LINENO
cv_http GET /api/products -H "Authorization: Bearer $CUSTOMER_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

cv_http GET "/api/products/$PROD_ID" -H "Authorization: Bearer $CUSTOMER_TOKEN"
DETAIL_STATUS="$CV_HTTP_STATUS"
DETAIL_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "Product list and product details are returned to customer" $LINENO
# Outcomes:
# 1. Product list request succeeds with HTTP 200
# 2. Product list contains the created product
# 3. Product detail request succeeds with HTTP 200
# 4. Product details match name, price, stock
[ "$LIST_STATUS" = "200" ] || cv_fail "expected list HTTP 200 got $LIST_STATUS" $LINENO # 1

echo "$LIST_BODY" | jq -e ".products[] | select(.id == $PROD_ID)" > /dev/null || cv_fail "product $PROD_ID not found in list" $LINENO # 2

[ "$DETAIL_STATUS" = "200" ] || cv_fail "expected detail HTTP 200 got $DETAIL_STATUS" $LINENO # 3

RET_NAME=$(echo "$DETAIL_BODY" | jq -r '.product.name')
RET_PRICE=$(echo "$DETAIL_BODY" | jq -r '.product.price')
RET_STOCK=$(echo "$DETAIL_BODY" | jq -r '.product.stock')

[ "$RET_NAME" = "$PROD_NAME" ] || cv_fail "expected name $PROD_NAME got $RET_NAME" $LINENO # 4
[ "$RET_PRICE" = "9.99" ] || cv_fail "expected price 9.99 got $RET_PRICE" $LINENO # 4
[ "$RET_STOCK" = "50" ] || cv_fail "expected stock 50 got $RET_STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out customer and admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_4"
