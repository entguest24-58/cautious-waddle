#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
MALFORMED_EMAIL="ann_${SUFFIX}.shop.com"
PASSWORD="password123"

# Given
cv_step Given "Visitor has a malformed email without @ sign" $LINENO
[ "$MALFORMED_EMAIL" != *"@"* ] || cv_fail "email should not contain @" $LINENO

# When
cv_step When "Visitor signs up with the malformed email" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$MALFORMED_EMAIL\",\"password\":\"$PASSWORD\"}"

# Then
cv_step Then "Sign-up is refused and no account exists for that email" $LINENO
# Outcomes:
# 1. Sign-up is refused with HTTP 400
# 2. No account exists for the malformed email (login attempt fails)
[ "$CV_HTTP_STATUS" = "400" ] || cv_fail "expected HTTP 400 got $CV_HTTP_STATUS" $LINENO # 1

cv_http POST /api/auth/login "{\"email\":\"$MALFORMED_EMAIL\",\"password\":\"$PASSWORD\"}"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected login to be refused with 401 got $CV_HTTP_STATUS" $LINENO # 2

# Cleanup
cv_step Cleanup "No account created to clean up" $LINENO
:

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_3"
