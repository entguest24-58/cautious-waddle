#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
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
cv_step Given "An existing product and an anonymous visitor" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"VisitorTest-$SUFFIX\",\"price\":25.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

# When
cv_step When "Visitor without authentication tries to create product, edit product, and change stock" $LINENO
cv_http POST /api/products "{\"name\":\"AnonProd-$SUFFIX\",\"price\":5.00,\"stock\":5}"
POST_STATUS="$CV_HTTP_STATUS"

cv_http PATCH "/api/products/$PROD_ID" '{"name":"AnonEdit"}'
PATCH_STATUS="$CV_HTTP_STATUS"

cv_http PUT "/api/products/$PROD_ID/stock" '{"stock":99}'
PUT_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "Each attempt is refused with 401 and product and stock remain unchanged" $LINENO
# Outcomes:
# 1. POST /api/products is refused with HTTP 401
# 2. PATCH /api/products/$PROD_ID is refused with HTTP 401
# 3. PUT /api/products/$PROD_ID/stock is refused with HTTP 401
# 4. Product name is unchanged
# 5. Product stock is unchanged
[ "$POST_STATUS" = "401" ] || cv_fail "expected HTTP 401 on POST got $POST_STATUS" $LINENO # 1
[ "$PATCH_STATUS" = "401" ] || cv_fail "expected HTTP 401 on PATCH got $PATCH_STATUS" $LINENO # 2
[ "$PUT_STATUS" = "401" ] || cv_fail "expected HTTP 401 on PUT got $PUT_STATUS" $LINENO # 3

cv_http GET "/api/products/$PROD_ID" 200
CURRENT_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
CURRENT_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$CURRENT_NAME" = "VisitorTest-$SUFFIX" ] || cv_fail "expected name VisitorTest-$SUFFIX got $CURRENT_NAME" $LINENO # 4
[ "$CURRENT_STOCK" = "10" ] || cv_fail "expected stock 10 got $CURRENT_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_6"
