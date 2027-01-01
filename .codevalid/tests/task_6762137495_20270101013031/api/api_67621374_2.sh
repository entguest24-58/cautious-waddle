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
cv_step Given "Product has stock 10 and customer puts 3 units in cart" $LINENO
get_admin_token
cv_http POST /api/products "{\"name\":\"Product-$SUFFIX\",\"price\":12.00,\"stock\":10}" 201 -H "Authorization: Bearer $ADMIN_TOKEN"
PRODUCT_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id')

cv_http POST /api/auth/signup "{\"email\":\"cust_${SUFFIX}@shop.com\",\"password\":\"password123\"}" 201
CUSTOMER_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

cv_http POST /api/cart/items "{\"product_id\":$PRODUCT_ID,\"quantity\":3}" 201 -H "Authorization: Bearer $CUSTOMER_TOKEN"

# When
cv_step When "Customer places order for 3 units" $LINENO
cv_http POST /api/orders '{"delivery_address":"123 Market St"}' -H "Authorization: Bearer $CUSTOMER_TOKEN"

# Then
cv_step Then "Stock is reduced to 7 and cart is empty" $LINENO
# Outcomes:
# 1. Order is created with HTTP 201
# 2. Product's stock is decreased by 3 to 7
# 3. Customer's cart is empty (0 items)
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

cv_http GET "/api/products/$PRODUCT_ID" 200
NEW_STOCK=$(echo "$CV_HTTP_BODY" | jq -r '.product.stock')
[ "$NEW_STOCK" = "7" ] || cv_fail "expected remaining stock 7 got $NEW_STOCK" $LINENO # 2

cv_http GET /api/cart 200 -H "Authorization: Bearer $CUSTOMER_TOKEN"
CART_ITEMS_LEN=$(echo "$CV_HTTP_BODY" | jq '.cart.items | length')
CART_COUNT=$(echo "$CV_HTTP_BODY" | jq '.cart.item_count')
[ "$CART_ITEMS_LEN" = "0" ] && [ "$CART_COUNT" = "0" ] || cv_fail "expected empty cart got len=$CART_ITEMS_LEN count=$CART_COUNT" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CUSTOMER_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_67621374_2"
