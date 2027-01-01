#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ORIG_EMAIL="cust_${SUFFIX}@shop.com"
NEW_EMAIL="updated_${SUFFIX}@shop.com"
PASSWORD="password123"
CUSTOMER_TOKEN=""

# Given
cv_step Given "Signed-in customer account with is_admin false" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$ORIG_EMAIL\",\"password\":\"$PASSWORD\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http GET /api/me 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
INITIAL_IS_ADMIN=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$INITIAL_IS_ADMIN" = "false" ] || cv_fail "expected initial is_admin false got $INITIAL_IS_ADMIN" $LINENO

# When
cv_step When "Customer updates account details including is_admin set to true" $LINENO
cv_http PATCH /api/me "{\"email\":\"$NEW_EMAIL\",\"is_admin\":true}" -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Request is accepted, details are saved, but is_admin remains false and cannot manage products" $LINENO
# Outcomes:
# 1. Update request succeeds with HTTP 200
# 2. Email is updated to new email
# 3. is_admin remains false
# 4. role remains customer
# 5. Customer cannot create a product (POST /api/products returns 403)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

UPDATED_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$UPDATED_EMAIL" = "$NEW_EMAIL" ] || cv_fail "expected email $NEW_EMAIL got $UPDATED_EMAIL" $LINENO # 2

UPDATED_IS_ADMIN=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$UPDATED_IS_ADMIN" = "false" ] || cv_fail "expected is_admin false got $UPDATED_IS_ADMIN" $LINENO # 3

UPDATED_ROLE=$(echo "$CV_HTTP_BODY" | jq -r '.user.role')
[ "$UPDATED_ROLE" = "customer" ] || cv_fail "expected role customer got $UPDATED_ROLE" $LINENO # 4

cv_http POST /api/products "{\"name\":\"HackedProd-$SUFFIX\",\"price\":1.00,\"stock\":1}" -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 on product creation got $CV_HTTP_STATUS" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_8"
