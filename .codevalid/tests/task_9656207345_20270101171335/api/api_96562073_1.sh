#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"

# Given
cv_step Given "Service is running" $LINENO
cv_prereq "BASE_URL is $BASE_URL" $LINENO

# When
cv_step When "Caller requests the health endpoint at /health" $LINENO
cv_http GET /health

# Then
cv_step Then "Service responds with HTTP 200 and status ok" $LINENO
# Outcomes:
# 1. HTTP status is 200
# 2. Response body status is ok
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 got $CV_HTTP_STATUS" $LINENO # 1

STATUS_VAL=$(echo "$CV_HTTP_BODY" | jq -r '.status // empty')
[ "$STATUS_VAL" = "ok" ] || cv_fail "expected status ok got $STATUS_VAL" $LINENO # 2

# Cleanup
cv_step Cleanup "No state changed" $LINENO
:

echo "CODEVALID_TEST_ASSERTION_OK:api_96562073_1"
