#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL_ORIG="Ann_${SUFFIX}@Shop.com"
EMAIL_DUPE="  ann_${SUFFIX}@shop.com  "
PASSWORD="password123"
ORIG_TOKEN=""

# Given
cv_step Given "Account exists for Ann@Shop.com" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_ORIG\",\"password\":\"$PASSWORD\"}" 201
ORIG_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')

# When
cv_step When "Visitor signs up with ' ann@shop.com ' differing only in case and spaces" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL_DUPE\",\"password\":\"password456\"}"

# Then
cv_step Then "Sign-up is refused as already registered and exactly one account exists" $LINENO
# Outcomes:
# 1. Sign-up is refused with HTTP 409
# 2. Error message states email is already registered
# 3. Only original account exists (login with password456 is refused)
# 4. Sign-in with trimmed lowercase email and original password succeeds
[ "$CV_HTTP_STATUS" = "409" ] || cv_fail "expected HTTP 409 got $CV_HTTP_STATUS" $LINENO # 1

echo "$CV_HTTP_BODY" | grep -qi "already registered" || cv_fail "expected 'already registered' in error message: $CV_HTTP_BODY" $LINENO # 2

cv_http POST /api/auth/login "{\"email\":\"$EMAIL_DUPE\",\"password\":\"password456\"}"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected second password login to fail with 401 got $CV_HTTP_STATUS" $LINENO # 3

cv_http POST /api/auth/login "{\"email\":\"$EMAIL_DUPE\",\"password\":\"$PASSWORD\"}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected original password login to succeed got $CV_HTTP_STATUS" $LINENO # 4

# Cleanup
cv_step Cleanup "Log out original user" $LINENO
if [ -n "$ORIG_TOKEN" ]; then
  cv_http POST /api/auth/logout -H "Authorization: Bearer $ORIG_TOKEN" || true
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_4"
