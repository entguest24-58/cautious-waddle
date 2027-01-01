#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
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
cv_step Given "Existing product with stock 10" $LINENO
get_admin_token
PROD_NAME="ProdKeepStock-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":10.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

# When
cv_step When "Admin tries to change stock quantity to a negative number" $LINENO
cv_http PATCH "/api/products/$PRODUCT_ID" '{"stock":-5}' -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Change is refused and product keeps previous stock quantity" $LINENO
# Outcomes:
# 1. Update request is refused with 4xx status (400)
# 2. Product keeps its previous stock quantity (10)
case "$CV_HTTP_STATUS" in
  4*) ;;
  *) cv_fail "expected 4xx status got $CV_HTTP_STATUS" $LINENO ;; # 1
esac

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$STORED_STOCK" = "10" ] || cv_fail "expected stock to stay at 10 got $STORED_STOCK" $LINENO # 2

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_9"
