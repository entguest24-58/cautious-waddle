#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""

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

STARTING_STOCK=5
NUM_CUSTOMERS=10

# Given
cv_step Given "Product has stock 5 and 10 customers each cart 1 unit" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":10.00,\"stock\":$STARTING_STOCK}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

TMP_DIR="$(mktemp -d)"
declare -a TOKENS=()

for i in $(seq 1 $NUM_CUSTOMERS); do
  cv_http POST /api/auth/signup "{\"email\":\"par_${i}_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
  T=$(echo "$CV_HTTP_BODY" | jq -r '.token')
  TOKENS+=("$T")
  cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":1}" 201 -H "Authorization: Bearer $T"
done

# When
cv_step When "10 customers fire orders simultaneously in parallel" $LINENO
PIDS=()
for i in $(seq 0 $((NUM_CUSTOMERS - 1))); do
  T="${TOKENS[$i]}"
  command curl -sS -X POST "$BASE_URL/api/orders" \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $T" \
    --data "{\"delivery_address\":\"Address $i\"}" \
    -w '%{http_code}' -o "$TMP_DIR/body_$i.json" > "$TMP_DIR/status_$i.txt" &
  PIDS+=($!)
done

for pid in "${PIDS[@]}"; do
  wait "$pid"
done

# Then
cv_step Then "Units sold does not exceed starting stock and stock never goes below zero" $LINENO
# Outcomes:
# 1. Total units in successful orders <= starting stock (5)
# 2. Product stock is never below zero (>= 0)
# 3. Remaining stock equals starting stock minus units sold
# 4. Total orders that succeeded plus remaining stock equals starting stock
SUCCESSFUL_ORDERS=0
for i in $(seq 0 $((NUM_CUSTOMERS - 1))); do
  STATUS=$(cat "$TMP_DIR/status_$i.txt")
  if [ "$STATUS" = "201" ]; then
    SUCCESSFUL_ORDERS=$((SUCCESSFUL_ORDERS + 1))
  fi
done

cv_http GET "/api/products/$PRODUCT_ID"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET product got $CV_HTTP_STATUS" $LINENO
FINAL_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')

[ "$SUCCESSFUL_ORDERS" -le "$STARTING_STOCK" ] || cv_fail "oversold: $SUCCESSFUL_ORDERS orders > $STARTING_STOCK starting stock" $LINENO # 1
[ "$FINAL_STOCK" -ge 0 ] || cv_fail "stock went below zero: $FINAL_STOCK" $LINENO # 2

EXPECTED_REMAINING=$((STARTING_STOCK - SUCCESSFUL_ORDERS))
[ "$FINAL_STOCK" -eq "$EXPECTED_REMAINING" ] || cv_fail "expected stock $EXPECTED_REMAINING got $FINAL_STOCK" $LINENO # 3, 4

# Cleanup
cv_step Cleanup "Clean up temp directory" $LINENO
rm -rf "$TMP_DIR"

echo "CODEVALID_TEST_ASSERTION_OK:api_37833390_6"
