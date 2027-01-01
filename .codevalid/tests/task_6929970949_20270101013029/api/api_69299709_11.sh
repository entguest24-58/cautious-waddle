#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
CUSTOMER_TOKEN=""
PRODUCT_ID=""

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
cv_step Given "Admin creates a product and customer signs in" $LINENO
get_admin_token
PROD_NAME="AdminProduct-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to change product price and stock" $LINENO
cv_http PATCH "/api/products/$PRODUCT_ID" '{"price":1.00,"stock":999}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is refused and product price and stock remain unchanged" $LINENO
# Outcomes:
# 1. Request is refused with 403 Forbidden (or 401)
# 2. Product name remains unchanged
# 3. Product price remains unchanged (20)
# 4. Product stock remains unchanged (10)
case "$CV_HTTP_STATUS" in
  401|403) ;;
  *) cv_fail "expected 401 or 403 got $CV_HTTP_STATUS" $LINENO ;; # 1
esac

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
STORED_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$STORED_NAME" = "$PROD_NAME" ] || cv_fail "expected unchanged name $PROD_NAME got $STORED_NAME" $LINENO # 2
[ "$STORED_PRICE" = "20" ] || cv_fail "expected unchanged price 20 got $STORED_PRICE" $LINENO # 3
[ "$STORED_STOCK" = "10" ] || cv_fail "expected unchanged stock 10 got $STORED_STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out users" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_11"
