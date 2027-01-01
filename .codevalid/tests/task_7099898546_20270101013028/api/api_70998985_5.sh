#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
CUSTOMER_TOKEN=""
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
cv_step Given "An existing product and a signed-in non-admin customer" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"OrigProd-$SUFFIX\",\"price\":15.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to create product, edit product, and change stock" $LINENO
cv_http POST /api/products "{\"name\":\"Illegal-$SUFFIX\",\"price\":1.00,\"stock\":1}" -H "Authorization: Bearer $CUSTOMER_TOKEN"
POST_STATUS="$CV_HTTP_STATUS"

cv_http PATCH "/api/products/$PROD_ID" '{"name":"HackedName"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"
PATCH_STATUS="$CV_HTTP_STATUS"

cv_http PUT "/api/products/$PROD_ID/stock" '{"stock":999}' -H "Authorization: Bearer $CUSTOMER_TOKEN"
PUT_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "Each attempt is refused and product and stock remain unchanged" $LINENO
# Outcomes:
# 1. Product creation is refused with HTTP 403
# 2. Product edit is refused with HTTP 403
# 3. Stock change is refused with HTTP 403
# 4. Existing product name is unchanged
# 5. Existing product stock is unchanged
[ "$POST_STATUS" = "403" ] || cv_fail "expected HTTP 403 on POST got $POST_STATUS" $LINENO # 1
[ "$PATCH_STATUS" = "403" ] || cv_fail "expected HTTP 403 on PATCH got $PATCH_STATUS" $LINENO # 2
[ "$PUT_STATUS" = "403" ] || cv_fail "expected HTTP 403 on PUT got $PUT_STATUS" $LINENO # 3

cv_http GET "/api/products/$PROD_ID" 200
CURRENT_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
CURRENT_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$CURRENT_NAME" = "OrigProd-$SUFFIX" ] || cv_fail "expected name OrigProd-$SUFFIX got $CURRENT_NAME" $LINENO # 4
[ "$CURRENT_STOCK" = "10" ] || cv_fail "expected stock 10 got $CURRENT_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customer and admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_5"
