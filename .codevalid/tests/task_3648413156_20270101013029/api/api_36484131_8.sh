#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
CUSTOMER_TOKEN=""

# Given
cv_step Given "Customer is registered and logged in" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

HACK_NAME="CustHacked-$SUFFIX"

# When
cv_step When "Customer tries to create a new product" $LINENO
cv_http POST /api/products "{\"name\":\"$HACK_NAME\",\"price\":1.00,\"stock\":100}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Creation is refused with 403 and product is not added to catalog" $LINENO
# Outcomes:
# 1. Product creation is refused with HTTP 403 Forbidden
# 2. No product with name CustHacked-$SUFFIX is created
# 3. Catalog does not contain the attempted product
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET /api/products 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
HACKED_COUNT=$(echo "$CV_HTTP_BODY" | jq --arg name "$HACK_NAME" '[.products[] | select(.name == $name)] | length')
[ "$HACKED_COUNT" = "0" ] || cv_fail "expected 0 products named $HACK_NAME got $HACKED_COUNT" $LINENO # 2
[ "$HACKED_COUNT" = "0" ] || cv_fail "catalog contains unauthorized product" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_8"
