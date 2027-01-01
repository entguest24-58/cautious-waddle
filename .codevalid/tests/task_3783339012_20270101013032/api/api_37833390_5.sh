#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
TOKEN_A=""
TOKEN_B=""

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
cv_step Given "Product has stock 5 and two customers each cart 3 units" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"user_a_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_A=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/auth/signup "{\"email\":\"user_b_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
TOKEN_B=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $TOKEN_A"
cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $TOKEN_B"

TMP_DIR="$(mktemp -d)"

# When
cv_step When "Both customers place orders at the same moment" $LINENO
command curl -sS -X POST "$BASE_URL/api/orders" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN_A" \
  --data '{"delivery_address":"Address A"}' \
  -w '%{http_code}' -o "$TMP_DIR/body_a.json" > "$TMP_DIR/status_a.txt" &
PID_A=$!

command curl -sS -X POST "$BASE_URL/api/orders" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN_B" \
  --data '{"delivery_address":"Address B"}' \
  -w '%{http_code}' -o "$TMP_DIR/body_b.json" > "$TMP_DIR/status_b.txt" &
PID_B=$!

wait "$PID_A" "$PID_B"

STATUS_A=$(cat "$TMP_DIR/status_a.txt")
STATUS_B=$(cat "$TMP_DIR/status_b.txt")

# Then
cv_step Then "Exactly one order succeeds, the other is refused, and stock reflects only the successful one" $LINENO
# Outcomes:
# 1. Exactly one order succeeds with 201
# 2. Exactly one order is refused with 409
# 3. Remaining stock equals 2 (5 - 3)
SUCCESSES=0
REFUSALS=0

if [ "$STATUS_A" = "201" ]; then SUCCESSES=$((SUCCESSES + 1)); fi
if [ "$STATUS_B" = "201" ]; then SUCCESSES=$((SUCCESSES + 1)); fi
if [ "$STATUS_A" = "409" ]; then REFUSALS=$((REFUSALS + 1)); fi
if [ "$STATUS_B" = "409" ]; then REFUSALS=$((REFUSALS + 1)); fi

[ "$SUCCESSES" = "1" ] || cv_fail "expected exactly 1 successful order got $SUCCESSES (A=$STATUS_A, B=$STATUS_B)" $LINENO # 1
[ "$REFUSALS" = "1" ] || cv_fail "expected exactly 1 refused order got $REFUSALS (A=$STATUS_A, B=$STATUS_B)" $LINENO # 2

cv_http GET "/api/products/$PRODUCT_ID"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET product got $CV_HTTP_STATUS" $LINENO
REMAINING_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$REMAINING_STOCK" = "2" ] || cv_fail "expected stock to be 2 got $REMAINING_STOCK" $LINENO # 3

# Cleanup
cv_step Cleanup "Clean up temp files and log out" $LINENO
rm -rf "$TMP_DIR"
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_A" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN_B" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_5"
