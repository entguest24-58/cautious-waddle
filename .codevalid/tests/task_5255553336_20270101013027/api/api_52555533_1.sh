#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL="cust_${SUFFIX}@shop.com"
PASSWORD="password123"
TOKEN=""

# Given
cv_step Given "Visitor selects a valid, unused email and password" $LINENO
cv_prereq "Checking email is not yet registered" $LINENO
cv_http POST /api/auth/login "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected unused email to fail login got $CV_HTTP_STATUS" $LINENO

# When
cv_step When "Visitor signs up with the valid unused email and password" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}"

# Then
cv_step Then "Account is created and identified by the email" $LINENO
# Outcomes:
# 1. Request succeeds with HTTP 201
# 2. Response user email matches registered email
# 3. Response contains user id
# 4. Response is_admin is false
# 5. Response role is customer
# 6. Response contains session token
# 7. GET /api/me with session token returns account details
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 got $CV_HTTP_STATUS" $LINENO # 1

RES_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$RES_EMAIL" = "$EMAIL" ] || cv_fail "expected email $EMAIL got $RES_EMAIL" $LINENO # 2

RES_ID=$(echo "$CV_HTTP_BODY" | jq -r '.user.id')
[ -n "$RES_ID" ] && [ "$RES_ID" != "null" ] || cv_fail "expected user id to be present" $LINENO # 3

IS_ADMIN=$(echo "$CV_HTTP_BODY" | jq -r '.user.is_admin')
[ "$IS_ADMIN" = "false" ] || cv_fail "expected is_admin false got $IS_ADMIN" $LINENO # 4

ROLE=$(echo "$CV_HTTP_BODY" | jq -r '.user.role')
[ "$ROLE" = "customer" ] || cv_fail "expected role customer got $ROLE" $LINENO # 5

TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
[ -n "$TOKEN" ] && [ "$TOKEN" != "null" ] || cv_fail "expected token in signup response" $LINENO # 6

cv_http GET /api/me -H "Authorization: Bearer $TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /api/me got $CV_HTTP_STATUS" $LINENO # 7
ME_EMAIL=$(echo "$CV_HTTP_BODY" | jq -r '.user.email')
[ "$ME_EMAIL" = "$EMAIL" ] || cv_fail "expected /api/me email $EMAIL got $ME_EMAIL" $LINENO # 7

# Cleanup
cv_step Cleanup "Log out customer" $LINENO
if [ -n "$TOKEN" ]; then
  cv_http POST /api/auth/logout -H "Authorization: Bearer $TOKEN" || true
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_1"
