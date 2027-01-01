#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
CONFIG_ADMIN_EMAIL="bootstrap-admin@shop.com"
ORDINARY_EMAIL="ordinary_${SUFFIX}@shop.com"
PASSWORD="password123"
CONFIG_ADMIN_TOKEN=""
ORDINARY_TOKEN=""

get_config_admin_token() {
  cv_http POST /api/auth/login "{\"email\":\"$CONFIG_ADMIN_EMAIL\",\"password\":\"$PASSWORD\"}"
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    CONFIG_ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/signup "{\"email\":\"$CONFIG_ADMIN_EMAIL\",\"password\":\"$PASSWORD\"}"
  if [ "$CV_HTTP_STATUS" = "201" ]; then
    CONFIG_ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
    return 0
  fi
  cv_http POST /api/auth/login "{\"email\":\"$CONFIG_ADMIN_EMAIL\",\"password\":\"$PASSWORD\"}" 200
  CONFIG_ADMIN_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
}

# Given
cv_step Given "Account designated in ADMIN_EMAILS and ordinary account not in configuration" $LINENO
get_config_admin_token

cv_http POST /api/auth/signup "{\"email\":\"$ORDINARY_EMAIL\",\"password\":\"$PASSWORD\"}" 201
ORDINARY_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Both accounts check their status and attempt to create products" $LINENO
cv_http GET /api/me 200 -H "Authorization: Bearer $CONFIG_ADMIN_TOKEN"
BOOTSTRAP_IS_ADMIN=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')

cv_http GET /api/me 200 -H "Authorization: Bearer $ORDINARY_TOKEN"
ORDINARY_IS_ADMIN=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')

cv_http POST /api/products "{\"name\":\"ConfigAdminProd-$SUFFIX\",\"price\":10.00,\"stock\":5}" -H "Authorization: Bearer $CONFIG_ADMIN_TOKEN"
ADMIN_PROD_STATUS="$CV_HTTP_STATUS"
ADMIN_PROD_ID=$(echo "$CV_HTTP_BODY" | jq -r '.product.id // empty')

cv_http POST /api/products "{\"name\":\"OrdProd-$SUFFIX\",\"price\":10.00,\"stock\":5}" -H "Authorization: Bearer $ORDINARY_TOKEN"
ORD_PROD_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "Configured account is admin without admin action and ordinary account is not" $LINENO
# Outcomes:
# 1. Configured account has is_admin true
# 2. Configured account can create product with HTTP 201
# 3. Ordinary account has is_admin false
# 4. Ordinary account creation attempt is refused with HTTP 403
[ "$BOOTSTRAP_IS_ADMIN" = "true" ] || cv_fail "expected bootstrap account is_admin true got $BOOTSTRAP_IS_ADMIN" $LINENO # 1
[ "$ADMIN_PROD_STATUS" = "201" ] || cv_fail "expected HTTP 201 from bootstrap admin product creation got $ADMIN_PROD_STATUS" $LINENO # 2
[ "$ORDINARY_IS_ADMIN" = "false" ] || cv_fail "expected ordinary account is_admin false got $ORDINARY_IS_ADMIN" $LINENO # 3
[ "$ORD_PROD_STATUS" = "403" ] || cv_fail "expected HTTP 403 from ordinary user product creation got $ORD_PROD_STATUS" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out accounts" $LINENO
cv_http POST /api/auth/logout -H "Authorization: Bearer $CONFIG_ADMIN_TOKEN" || true
cv_http POST /api/auth/logout -H "Authorization: Bearer $ORDINARY_TOKEN" || true

echo "CODEVALID_TEST_ASSERTION_OK:api_70998985_9"
