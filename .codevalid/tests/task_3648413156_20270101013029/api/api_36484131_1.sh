#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
ADMIN_TOKEN=""
CUSTOMER_TOKEN=""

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
cv_step Given "Admin adds an in-stock product and a zero-stock product" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"InStock-$SUFFIX\",\"price\":10.00,\"stock\":5}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
IN_STOCK_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/products "{\"name\":\"OutOfStock-$SUFFIX\",\"price\":20.00,\"stock\":0}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
OUT_STOCK_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Customer loads the product catalog" $LINENO
cv_http GET /api/products -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Every added product is returned with name, price, and availability" $LINENO
# Outcomes:
# 1. Catalog request succeeds with HTTP 200
# 2. In-stock product is returned with correct name, price (10.00), and available=true (availability=in_stock)
# 3. Zero-stock product is returned with correct name, price (20.00), and available=false (availability=out_of_stock)
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

IN_NAME=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$IN_STOCK_ID" '.products[] | select(.id == $pid) | .name')
IN_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$IN_STOCK_ID" '.products[] | select(.id == $pid) | .price')
IN_AVAIL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$IN_STOCK_ID" '.products[] | select(.id == $pid) | .available')
IN_AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$IN_STOCK_ID" '.products[] | select(.id == $pid) | .availability')

[ "$IN_NAME" = "InStock-$SUFFIX" ] || cv_fail "expected in-stock name InStock-$SUFFIX got $IN_NAME" $LINENO # 2
[ "$IN_PRICE" = "10" -o "$IN_PRICE" = "10.00" ] || cv_fail "expected in-stock price 10 got $IN_PRICE" $LINENO # 2
[ "$IN_AVAIL" = "true" ] && [ "$IN_AVAILABILITY" = "in_stock" ] || cv_fail "expected available true/in_stock got $IN_AVAIL/$IN_AVAILABILITY" $LINENO # 2

OUT_NAME=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$OUT_STOCK_ID" '.products[] | select(.id == $pid) | .name')
OUT_PRICE=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$OUT_STOCK_ID" '.products[] | select(.id == $pid) | .price')
OUT_AVAIL=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$OUT_STOCK_ID" '.products[] | select(.id == $pid) | .available')
OUT_AVAILABILITY=$(echo "$CV_HTTP_BODY" | jq -r --argjson pid "$OUT_STOCK_ID" '.products[] | select(.id == $pid) | .availability')

[ "$OUT_NAME" = "OutOfStock-$SUFFIX" ] || cv_fail "expected out-of-stock name OutOfStock-$SUFFIX got $OUT_NAME" $LINENO # 3
[ "$OUT_PRICE" = "20" -o "$OUT_PRICE" = "20.00" ] || cv_fail "expected out-of-stock price 20 got $OUT_PRICE" $LINENO # 3
[ "$OUT_AVAIL" = "false" ] && [ "$OUT_AVAILABILITY" = "out_of_stock" ] || cv_fail "expected available false/out_of_stock got $OUT_AVAIL/$OUT_AVAILABILITY" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_36484131_1"
