#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_A_TOKEN=""
ADMIN_B_TOKEN=""
PRODUCT_ID=""

get_admin_a_token() {
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    ADMIN_A_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/signup '{"email":"admin@shop.com","password":"password123"}'
  if [ "$CV_HTTP_STATUS" = "201" ]; then
    ADMIN_A_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/login '{"email":"admin@shop.com","password":"password123"}' 200
  ADMIN_A_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
}

# Given
cv_step Given "Admin A creates product and Admin B is granted admin role" $LINENO
get_admin_a_token

ORIG_NAME="AdminAProd-$SUFFIX"
cv_http POST /api/products "{\"name\":\"$ORIG_NAME\",\"price\":15.00,\"stock\":8}" 201 -H "Authorization: Bearer $ADMIN_A_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"admin_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
ADMIN_B_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
ADMIN_B_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http PUT "/api/users/$ADMIN_B_ID/admin" '{"is_admin":true}' 200 -H "Authorization: Bearer $ADMIN_A_TOKEN"

# When
cv_step When "Admin B changes product name, price, and stock" $LINENO
NEW_NAME="AdminBProd-$SUFFIX"
cv_http PATCH "/api/products/$PRODUCT_ID" "{\"name\":\"$NEW_NAME\",\"price\":30.00,\"stock\":20}" -H "Authorization: Bearer $ADMIN_B_TOKEN"

# Then
cv_step Then "Change is accepted and product reflects Admin B's values" $LINENO
# Outcomes:
# 1. Update request succeeds with HTTP 200
# 2. Returned product has name updated by Admin B
# 3. Returned product has price updated by Admin B (30)
# 4. Returned product has stock updated by Admin B (20)
# 5. GET /api/products/:id confirms updated name, price, and stock
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

RES_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
[ "$RES_NAME" = "$NEW_NAME" ] || cv_fail "expected name $NEW_NAME got $RES_NAME" $LINENO # 2

RES_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
[ "$RES_PRICE" = "30" ] || cv_fail "expected price 30 got $RES_PRICE" $LINENO # 3

RES_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$RES_STOCK" = "20" ] || cv_fail "expected stock 20 got $RES_STOCK" $LINENO # 4

cv_http GET "/api/products/$PRODUCT_ID" 200
STORED_NAME=$(echo "$CV_HTTP_BODY" | jq -r '.product.name')
STORED_PRICE=$(echo "$CV_HTTP_BODY" | jq -r '.product.price')
STORED_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$STORED_NAME" = "$NEW_NAME" ] || cv_fail "expected stored name $NEW_NAME got $STORED_NAME" $LINENO # 5
[ "$STORED_PRICE" = "30" ] || cv_fail "expected stored price 30 got $STORED_PRICE" $LINENO # 5
[ "$STORED_STOCK" = "20" ] || cv_fail "expected stored stock 20 got $STORED_STOCK" $LINENO # 5

# Cleanup
cv_step Cleanup "Log out admins" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_A_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ADMIN_B_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_69299709_8"
