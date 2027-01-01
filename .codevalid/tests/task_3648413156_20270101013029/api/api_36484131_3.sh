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
cv_step Given "Admin sets a product's stock to exactly one" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"OneProd-$SUFFIX\",\"price\":18.00,\"stock\":1}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer loads the catalog" $LINENO
cv_http GET /api/products -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Product is shown as available, not out of stock" $LINENO
# Outcomes:
# 1. Catalog returns HTTP 200
# 2. Product is listed in catalog
# 3. Product is marked as available (available=true, availability=in_stock) and not out of stock
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

PROD_EXISTS=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '[.products[] | select(.id == $pid)] | length')
[ "$PROD_EXISTS" = "1" ] || cv_fail "expected product $PRODUCT_ID to be in catalog" $LINENO # 2

AVAIL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.products[] | select(.id == $pid) | .available')
AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PRODUCT_ID" '.products[] | select(.id == $pid) | .availability')
[ "$AVAIL" = "true" ] && [ "$AVAILABILITY" = "in_stock" ] || cv_fail "expected available true/in_stock got available=$AVAIL availability=$AVAILABILITY" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_3"
