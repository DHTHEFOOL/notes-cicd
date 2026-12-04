#!/usr/bin/env bash
# Triển khai một phiên bản image lên máy chủ rồi kiểm tra /health.
# Cách dùng: bash deploy/deploy.sh <tag-image>   (tag = commit hash)
set -euo pipefail

TAG="${1:?Cách dùng: deploy.sh <tag-image>}"
DEPLOY_DIR="${DEPLOY_DIR:-$HOME/notes-deploy}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HEALTH_URL="${HEALTH_URL:-http://localhost:8000/health}"

export IMAGE_TAG="$TAG"
compose() {
  docker compose -p notes -f "$SCRIPT_DIR/docker-compose.prod.yml" \
    --env-file "$DEPLOY_DIR/.env" "$@"
}

echo "== Bắt đầu triển khai image tag $TAG lúc $(date '+%F %T')"
echo "== Phiên bản đang chạy trước đó: $(cat "$DEPLOY_DIR/current_tag" 2>/dev/null || echo 'chưa có')"

echo "== Kéo image từ GHCR"
compose pull app

echo "== Khởi động lại dịch vụ"
compose up -d
compose ps

echo "== Health check"
bash "$SCRIPT_DIR/healthcheck.sh" "$HEALTH_URL"

# Ghi lại phiên bản chạy tốt (dùng cho rollback ở tuần sau)
echo "$TAG" > "$DEPLOY_DIR/current_tag"
echo "$(date '+%F %T') $TAG" >> "$DEPLOY_DIR/deploy_history.log"

# Xóa image không còn tag (không xóa image cũ còn tag để có thể quay lại)
docker image prune -f > /dev/null

echo "== Triển khai thành công $TAG, tổng thời gian ${SECONDS}s"
