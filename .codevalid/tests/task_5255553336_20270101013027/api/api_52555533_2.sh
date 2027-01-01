#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL="ann_${SUFFIX}@shop.com"
ORIG_PASSWORD="password123"
SECOND_PASSWORD="otherpassword456"
ORIG_TOKEN=""

# Given
cv_step Given "An account already exists for the email" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL\",\"password\":\"$ORIG_PASSWORD\"}" 201
ORIG_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Visitor signs up again with the same email" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL\",\"password\":\"$SECOND_PASSWORD\"}"

# Then
cv_step Then "Sign-up is refused with already registered message and no second account is created" $LINENO
# Outcomes:
# 1. Sign-up is refused with HTTP 409
# 2. Refusal message states the email is already registered
# 3. Only original account exists (login with second password fails, login with original succeeds)
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

echo "$CV_HTTP_BODY" | grep -qi "already registered" || cv_fail "expected 'already registered' in error message: $CV_HTTP_BODY" $LINENO # 2

cv_http POST /api/auth/login "{\"email\":\"$EMAIL\",\"password\":\"$SECOND_PASSWORD\"}"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected login with second password to fail with 401 got $CV_HTTP_STATUS" $LINENO # 3

cv_http POST /api/auth/login "{\"email\":\"$EMAIL\",\"password\":\"$ORIG_PASSWORD\"}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected login with original password to succeed got $CV_HTTP_STATUS" $LINENO # 3

# Cleanup
cv_step Cleanup "Log out original user" $LINENO
if [ -n "$ORIG_TOKEN" ]; then
  cv_http POST /api/auth/logout -H "Authorization: Bearer $ORIG_TOKEN" || true
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_2"
