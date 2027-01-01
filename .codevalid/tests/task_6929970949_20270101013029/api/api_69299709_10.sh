#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
CUSTOMER_TOKEN=""
PROD_NAME="CustProd-$SUFFIX"

# Given
cv_step Given "Signed-in customer who is not an admin" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer tries to create a product" $LINENO
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":10.00,\"stock\":5}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is refused and no product appears in the store" $LINENO
# Outcomes:
# 1. Request is refused with 403 Forbidden (or 401)
# 2. No product with the given name appears in the store
case "$CV_HTTP_STATUS" in
  401|403) ;;
  *) cv_fail "expected 401 or 403 got $CV_HTTP_STATUS" $LINENO ;; # 1
esac

cv_http GET /api/products 200
FOUND_COUNT=$(echo "$CV_HTTP_BODY" | jq --arg name "$PROD_NAME" '[.products[] | select(.name == $name)] | length')
[ "$FOUND_COUNT" = "0" ] || cv_fail "expected 0 products with name $PROD_NAME got $FOUND_COUNT" $LINENO # 2

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_10"
