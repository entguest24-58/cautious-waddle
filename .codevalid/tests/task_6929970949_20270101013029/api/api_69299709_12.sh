#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
PRODUCT_ID=""
VISITOR_PROD="VisitorProd-$SUFFIX"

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
cv_step Given "Admin creates an existing product" $LINENO
get_admin_token
EXISTING_NAME="ExistingProd-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$EXISTING_NAME\",\"price\":20.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

# When
cv_step When "Signed-out visitor tries to create and change products" $LINENO
cv_http POST /api/products "{\"name\":\"$VISITOR_PROD\",\"price\":10.00,\"stock\":5}"
POST_STATUS="$CV_HTTP_STATUS"

cv_http PATCH "/api/products/$PRODUCT_ID" "{\"name\":\"Hacked-$SUFFIX\",\"price\":1.00,\"stock\":0}"
PATCH_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "Both requests are refused and no product is created or changed" $LINENO
# Outcomes:
# 1. Product creation attempt is refused with 401 Unauthorized (or 403)
# 2. No product was created with the visitor's product name
# 3. Product change attempt is refused with 401 Unauthorized (or 403)
# 4. Existing product remains unchanged in name, price, and stock
case "$POST_STATUS" in
  401|403) ;;
  *) cv_fail "expected 401 or 403 on POST got $POST_STATUS" $LINENO ;; # 1
esac

cv_http GET /api/products 200
FOUND_COUNT=$(echo "$CV_HTTP_BODY" | jq --arg name "$VISITOR_PROD" '[.products[] | select(.name == $name)] | length')
[ "$FOUND_COUNT" = "0" ] || cv_fail "expected 0 visitor products created got $FOUND_COUNT" $LINENO # 2

case "$PATCH_STATUS" in
  401|403) ;;
  *) cv_fail "expected 401 or 403 on PATCH got $PATCH_STATUS" $LINENO ;; # 3
esac

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
STORED_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$STORED_NAME" = "$EXISTING_NAME" ] || cv_fail "expected unchanged name $EXISTING_NAME got $STORED_NAME" $LINENO # 4
[ "$STORED_PRICE" = "20" ] || cv_fail "expected unchanged price 20 got $STORED_PRICE" $LINENO # 4
[ "$STORED_STOCK" = "10" ] || cv_fail "expected unchanged stock 10 got $STORED_STOCK" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_12"
