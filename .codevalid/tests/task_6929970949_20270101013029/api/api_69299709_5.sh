#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
PROD_NAME="FracStock-$SUFFIX"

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
cv_step Given "Signed-in admin user" $LINENO
get_admin_token

# When
cv_step When "Admin tries to create a product with fractional stock quantity" $LINENO
cv_http POST /api/products "{\"name\":\"$PROD_NAME\",\"price\":10.00,\"stock\":2.5}" -H "Authorization: Bearer $ADMIN_TOKEN"

# Then
cv_step Then "Request is refused and no product is created" $LINENO
# Outcomes:
# 1. Request is refused with 4xx status (400)
# 2. No product with the given name is created
case "$CV_HTTP_STATUS" in
  4*) ;;
  *) cv_fail "expected 4xx status got $CV_HTTP_STATUS" $LINENO ;; # 1
esac

cv_http GET /api/products 200
FOUND_COUNT=$(echo "$CV_HTTP_BODY" | jq --arg name "$PROD_NAME" '[.products[] | select(.name == $name)] | length')
[ "$FOUND_COUNT" = "0" ] || cv_fail "expected 0 products created with name $PROD_NAME got $FOUND_COUNT" $LINENO # 2

# Cleanup
cv_step Cleanup "Log out admin" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_5"
