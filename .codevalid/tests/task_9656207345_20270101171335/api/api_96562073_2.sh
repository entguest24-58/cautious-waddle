#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"

# Given
cv_step Given "Caller requests health check without user data, credentials or setup" $LINENO
cv_prereq "No authorization headers or cookies provided" $LINENO

# When
cv_step When "Caller requests /health" $LINENO
cv_http GET /health

# Then
cv_step Then "Service reports healthy without depending on records or setup" $LINENO
# Outcomes:
# 1. HTTP status is 200
# 2. JSON response body status is ok
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

STATUS_VAL=$(echo "$CV_HTTP_BODY" | jq -r '.status // empty')
[ "$STATUS_VAL" = "ok" ] || cv_fail "expected status ok got $STATUS_VAL" $LINENO # 2

# Cleanup
cv_step Cleanup "No state changed" $LINENO
:

echo "CODEVALID_TEST_ASSERTION_OK:api_96562073_2"
