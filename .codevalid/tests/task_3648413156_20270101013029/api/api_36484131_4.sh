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
cv_step Given "Customer loads catalog before admin adds a new product" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http GET /api/products 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"

get_admin_token
cv_http POST /api/products "{\"name\":\"NewProd-$SUFFIX\",\"price\":22.00,\"stock\":8}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
NEW_PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

# When
cv_step When "Customer loads the catalog again" $LINENO
cv_http GET /api/products -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "New product is returned with name, price, and availability" $LINENO
# Outcomes:
# 1. Catalog returns HTTP 200
# 2. The newly added product is now present in the catalog
# 3. The new product has the correct name (NewProd-$SUFFIX)
# 4. The new product has the correct price (22.00)
# 5. The new product has correct availability (available=true, availability=in_stock)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

PROD_EXISTS=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$NEW_PROD_ID" '[.products[] | select(.id == $pid)] | length')
[ "$PROD_EXISTS" = "1" ] || cv_fail "expected new product $NEW_PROD_ID to be in catalog" $LINENO # 2

PROD_NAME=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$NEW_PROD_ID" '.products[] | select(.id == $pid) | .name')
[ "$PROD_NAME" = "NewProd-$SUFFIX" ] || cv_fail "expected product name NewProd-$SUFFIX got $PROD_NAME" $LINENO # 3

PROD_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$NEW_PROD_ID" '.products[] | select(.id == $pid) | .price')
[ "$PROD_PRICE" = "22" -o "$PROD_PRICE" = "22.00" ] || cv_fail "expected product price 22 got $PROD_PRICE" $LINENO # 4

AVAIL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$NEW_PROD_ID" '.products[] | select(.id == $pid) | .available')
AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$NEW_PROD_ID" '.products[] | select(.id == $pid) | .availability')
[ "$AVAIL" = "true" ] && [ "$AVAILABILITY" = "in_stock" ] || cv_fail "expected available true/in_stock got available=$AVAIL availability=$AVAILABILITY" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_4"
