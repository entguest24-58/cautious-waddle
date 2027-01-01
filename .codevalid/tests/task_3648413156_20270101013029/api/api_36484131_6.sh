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
cv_step Given "Admin changes in-stock product to zero stock and out-of-stock product to positive stock" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"StockA-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_A_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"StockB-$SUFFIX\",\"price\":15.00,\"stock\":0}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_B_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http PUT "/api/products/$PROD_A_ID/stock" '{"stock":0}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"
cv_http PUT "/api/products/$PROD_B_ID/stock" '{"stock":4}' 200 -H "Authorization: Bearer $ADMIN_TOKEN"

# When
cv_step When "Customer loads the catalog again" $LINENO
cv_http GET /api/products -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Product A is shown as out of stock and Product B as available" $LINENO
# Outcomes:
# 1. Catalog returns HTTP 200
# 2. Product A is now shown as out of stock (available=false, availability=out_of_stock)
# 3. Product B is now shown as available (available=true, availability=in_stock)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

A_AVAIL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_A_ID" '.products[] | select(.id == $pid) | .available')
A_AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_A_ID" '.products[] | select(.id == $pid) | .availability')
[ "$A_AVAIL" = "false" ] && [ "$A_AVAILABILITY" = "out_of_stock" ] || cv_fail "expected Product A out of stock got available=$A_AVAIL availability=$A_AVAILABILITY" $LINENO # 2

B_AVAIL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_B_ID" '.products[] | select(.id == $pid) | .available')
B_AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$PROD_B_ID" '.products[] | select(.id == $pid) | .availability')
[ "$B_AVAIL" = "true" ] && [ "$B_AVAILABILITY" = "in_stock" ] || cv_fail "expected Product B available got available=$B_AVAIL availability=$B_AVAILABILITY" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_6"
