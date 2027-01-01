#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
EMAIL="cust_a_${SUFFIX}@shop.com"
CORRECT_PASS="correctpass123"
WRONG_PASS="wrongpass999"
ORIG_TOKEN=""

# Given
cv_step Given "Customer A has registered an account with a password" $LINENO
cv_http POST /api/auth/signup "{\"email\":\"$EMAIL\",\"password\":\"$CORRECT_PASS\"}" 201
ORIG_TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token')
cv_http POST /api/auth/logout -H "Authorization: Bearer $ORIG_TOKEN"

# When
cv_step When "Someone attempts to sign in with Customer A's email and a wrong password" $LINENO
cv_http POST /api/auth/login "{\"email\":\"$EMAIL\",\"password\":\"$WRONG_PASS\"}"

# Then
cv_step Then "Sign-in is refused and caller is not signed in as Customer A" $LINENO
# Outcomes:
# 1. Sign-in is refused with HTTP 401 Unauthorized
# 2. No session token is granted for Customer A
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected HTTP 401 got $CV_HTTP_STATUS" $LINENO # 1

TOKEN=$(echo "$CV_HTTP_BODY" | jq -r '.token // empty')
[ -z "$TOKEN" ] || cv_fail "expected no token in failed login got $TOKEN" $LINENO # 2

# Cleanup
cv_step Cleanup "No session created to clean up" $LINENO
:

echo "CODEVALID_TEST_ASSERTION_OK:api_52555533_14"
