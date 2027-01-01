#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL="shortpass_${SUFFIX}@shop.com"
PASSWORD_7="short7c" # 7 characters

# Given
cv_step Given "Visitor selects a 7-character password" $LINENO
[ "${#PASSWORD_7}" -eq 7 ] || cv_fail "password must be exactly 7 characters" $LINENO

# When
cv_step When "Visitor signs up with the 7-character password" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD_7\"}"

# Then
cv_step Then "Sign-up is refused and no account exists for that email" $LINENO
# Outcomes:
# 1. Sign-up is refused with HTTP 400
# 2. No account exists for that email (login fails with 401)
[ "$CV_HTTP_STATUS" = "400" ] || cv_fail "expected HTTP 400 got $CV_HTTP_STATUS" $LINENO # 1

cv_http POST /api/auth/login "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD_7\"}"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected login to fail with 401 got $CV_HTTP_STATUS" $LINENO # 2

# Cleanup
cv_step Cleanup "No account created to clean up" $LINENO
:

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_12"
