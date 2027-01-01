#!/usr/bin/env bash
# CodeValid health check: starts the store API against a throwaway database,
# calls GET /health, and passes only if it answers {"status":"ok"}.
# Needs Node.js >= 22.13 and nothing else (the app has no npm dependencies).
set -euo pipefail

cd "$(dirname "$0")/../.."

PORT="${PORT:-$(( 20000 + RANDOM % 20000 ))}"
TMP_DIR="$(mktemp -d)"
LOG="$TMP_DIR/server.log"

PORT="$PORT" DATABASE_PATH="$TMP_DIR/health.db" \
  node --disable-warning=ExperimentalWarning src/server.js >"$LOG" 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true; rm -rf "$TMP_DIR"' EXIT

for _ in $(seq 1 50); do
  if BODY="$(node -e "fetch('http://127.0.0.1:$PORT/health').then(r=>r.text()).then(t=>{console.log(t)}).catch(()=>process.exit(1))" 2>/dev/null)"; then
    if [ "$BODY" = '{"status":"ok"}' ]; then
      echo "CODEVALID_HEALTH_OK: store API answered /health on port $PORT"
      exit 0
    fi
    echo "CODEVALID_HEALTH_FAIL: unexpected /health response: $BODY"
    exit 1
  fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "CODEVALID_HEALTH_FAIL: server exited during startup"; cat "$LOG"; exit 1
  fi
  sleep 0.2
done

echo "CODEVALID_HEALTH_FAIL: server did not answer /health within 10s"
cat "$LOG"
exit 1
