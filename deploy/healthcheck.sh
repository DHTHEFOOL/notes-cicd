#!/usr/bin/env bash
# Gọi /health nhiều lần cho tới khi trả về 200, quá số lần thì báo lỗi.
# Cách dùng: bash deploy/healthcheck.sh [url]
set -u

URL="${1:-http://localhost:8000/health}"
RETRIES="${RETRIES:-30}"
DELAY="${DELAY:-2}"
BODY="$(mktemp)"
trap 'rm -f "$BODY"' EXIT

for i in $(seq 1 "$RETRIES"); do
  CODE="$(curl -s -o "$BODY" -w '%{http_code}' --max-time 3 "$URL" || true)"
  if [ "$CODE" = "200" ]; then
    echo "Health check OK (lần $i/$RETRIES): $(cat "$BODY")"
    exit 0
  fi
  echo "Lần $i/$RETRIES: HTTP $CODE, thử lại sau ${DELAY}s"
  sleep "$DELAY"
done

echo "Health check THẤT BẠI sau $RETRIES lần: $URL"
exit 1
