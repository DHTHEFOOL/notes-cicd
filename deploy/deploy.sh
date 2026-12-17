#!/usr/bin/env bash
# Triển khai một phiên bản image lên máy chủ rồi kiểm tra /health.
# Health check thất bại thì tự động rollback về phiên bản chạy tốt gần nhất
# (ghi trong current_tag) và kết thúc với mã lỗi để job deploy báo đỏ.
#
# Cách dùng: bash deploy/deploy.sh <tag-image>   (tag = commit hash)
# Mã thoát: 0 triển khai thành công
#           1 triển khai thất bại, đã rollback thành công (hoặc không có bản cũ)
#           2 triển khai thất bại và rollback cũng thất bại
# Khi chạy trong GitHub Actions, script ghi thêm output "status" (ok, rollback_ok,
# rollback_fail, fail_no_previous, invalid_tag) để job thông báo phân biệt các trường hợp.
set -euo pipefail

TAG="${1:?Cách dùng: deploy.sh <tag-image>}"
DEPLOY_DIR="${DEPLOY_DIR:-$HOME/notes-deploy}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HEALTH_URL="${HEALTH_URL:-http://localhost:8000/health}"
HISTORY="$DEPLOY_DIR/deploy_history.log"

# Ghi trạng thái cho GitHub Actions; chạy tay ngoài Actions thì bỏ qua
set_status() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "status=$1" >> "$GITHUB_OUTPUT"
  fi
}

# Tag phải là commit hash (7–40 ký tự hex), tránh chèn lệnh qua tham số
if ! [[ "$TAG" =~ ^[0-9a-f]{7,40}$ ]]; then
  echo "Tag không hợp lệ: '$TAG' (phải là commit hash)"
  set_status invalid_tag
  exit 1
fi

compose() {
  docker compose -p notes -f "$SCRIPT_DIR/docker-compose.prod.yml" \
    --env-file "$DEPLOY_DIR/.env" "$@"
}

log_history() {
  echo "$(date '+%F %T') $*" >> "$HISTORY"
}

# Chạy service app với một tag rồi health check; trả 0 nếu đạt
start_and_check() {
  local tag="$1"
  export IMAGE_TAG="$tag"
  # Gọi trong if nên set -e không có tác dụng: tự kiểm tra từng bước
  compose up -d || return 1
  compose ps || true
  bash "$SCRIPT_DIR/healthcheck.sh" "$HEALTH_URL"
}

PREV_TAG="$(cat "$DEPLOY_DIR/current_tag" 2>/dev/null || true)"

echo "== Bắt đầu triển khai image tag $TAG lúc $(date '+%F %T')"
echo "== Phiên bản đang chạy trước đó: ${PREV_TAG:-chưa có}"

echo "== Kéo image từ GHCR"
export IMAGE_TAG="$TAG"
T0=$SECONDS
compose pull --quiet app
echo "== Kéo image xong sau $((SECONDS - T0))s"

echo "== Khởi động và health check phiên bản mới"
T0=$SECONDS
if start_and_check "$TAG"; then
  echo "$TAG" > "$DEPLOY_DIR/current_tag"
  log_history "OK $TAG"
  set_status ok
  # Xóa image không còn tag (giữ image cũ còn tag để có thể rollback)
  docker image prune -f > /dev/null
  echo "== Khởi động + health check mất $((SECONDS - T0))s"
  echo "== Triển khai thành công $TAG, tổng thời gian ${SECONDS}s"
  exit 0
fi

echo "== Phiên bản $TAG KHÔNG đạt health check sau $((SECONDS - T0))s"
echo "== Log 30 dòng cuối của container app:"
compose logs --tail 30 app || true

if [ -z "$PREV_TAG" ] || [ "$PREV_TAG" = "$TAG" ]; then
  log_history "FAIL $TAG (không có phiên bản cũ để rollback)"
  set_status fail_no_previous
  echo "== Không có phiên bản cũ để rollback"
  exit 1
fi

echo "== ROLLBACK về phiên bản $PREV_TAG"
T_RB=$SECONDS
if start_and_check "$PREV_TAG"; then
  log_history "FAIL $TAG -> ROLLBACK $PREV_TAG OK"
  set_status rollback_ok
  echo "== Rollback thành công sau $((SECONDS - T_RB))s, đang chạy lại $PREV_TAG"
  echo "== Tổng thời gian ${SECONDS}s. Triển khai $TAG thất bại."
  exit 1
fi

log_history "FAIL $TAG -> ROLLBACK $PREV_TAG FAIL"
set_status rollback_fail
echo "== ROLLBACK CŨNG THẤT BẠI, cần xử lý thủ công"
exit 2
