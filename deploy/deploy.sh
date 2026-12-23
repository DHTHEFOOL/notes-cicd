#!/usr/bin/env bash
# Triển khai một phiên bản image lên máy chủ rồi kiểm tra /health.
# Health check thất bại thì tự động rollback về phiên bản chạy tốt gần nhất
# (ghi trong current_tag) và kết thúc với mã lỗi để job deploy báo đỏ.
#
# Cách dùng: bash deploy/deploy.sh <tag-image>   (tag = commit hash)
# Chọn môi trường bằng biến môi trường (mặc định là production như các tuần trước):
#   ENV_NAME         tên môi trường ghi vào nhật ký: staging hoặc production
#   DEPLOY_DIR       thư mục chứa .env, current_tag, deploy_history.log, deploy_metrics.csv
#   COMPOSE_PROJECT  tên project Docker Compose; mỗi project có container, mạng, volume riêng
#   APP_PORT         cổng trên máy chủ do nginx mở; nginx chuyển tiếp vào app (cổng 8000
#                    trong mạng Docker), app không mở cổng ra máy chủ
# Mã thoát: 0 triển khai thành công
#           1 triển khai thất bại, đã rollback thành công (hoặc không có bản cũ)
#           2 triển khai thất bại và rollback cũng thất bại
# Khi chạy trong GitHub Actions, script ghi thêm output "status" (ok, rollback_ok,
# rollback_fail, fail_no_previous, invalid_tag, invalid_config, missing_env)
# để job thông báo phân biệt các trường hợp.
set -euo pipefail

TAG="${1:?Cách dùng: deploy.sh <tag-image>}"
ENV_NAME="${ENV_NAME:-production}"
DEPLOY_DIR="${DEPLOY_DIR:-$HOME/notes-deploy}"
COMPOSE_PROJECT="${COMPOSE_PROJECT:-notes}"
APP_PORT="${APP_PORT:-8000}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HEALTH_URL="${HEALTH_URL:-http://localhost:${APP_PORT}/health}"
HISTORY="$DEPLOY_DIR/deploy_history.log"
METRICS="$DEPLOY_DIR/deploy_metrics.csv"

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

# Tên môi trường, tên project và cổng chỉ nhận giá trị đơn giản
if ! [[ "$ENV_NAME" =~ ^[a-z][a-z0-9-]{0,30}$ && "$COMPOSE_PROJECT" =~ ^[a-z][a-z0-9-]{0,30}$ \
      && "$APP_PORT" =~ ^[0-9]{2,5}$ ]]; then
  echo "Cấu hình không hợp lệ: ENV_NAME=$ENV_NAME COMPOSE_PROJECT=$COMPOSE_PROJECT APP_PORT=$APP_PORT"
  set_status invalid_config
  exit 1
fi

# Mỗi môi trường có file .env riêng (mật khẩu DB riêng), không nằm trong repo
if [ ! -f "$DEPLOY_DIR/.env" ]; then
  echo "Thiếu file $DEPLOY_DIR/.env của môi trường $ENV_NAME"
  set_status missing_env
  exit 1
fi
export APP_PORT

compose() {
  docker compose -p "$COMPOSE_PROJECT" -f "$SCRIPT_DIR/docker-compose.prod.yml" \
    --env-file "$DEPLOY_DIR/.env" "$@"
}

# Cấu hình nginx: bản trong repo (thư mục làm việc của runner, staging và production dùng chung)
# được chép vào thư mục riêng của từng môi trường rồi mới gắn vào container. Nhờ vậy khi staging
# lấy commit mới, cấu hình của production chỉ đổi khi production được triển khai.
NGINX_SRC="$SCRIPT_DIR/nginx"
NGINX_CONF_DIR="$DEPLOY_DIR/nginx"
# Mã băm cấu hình gắn vào nhãn container: cấu hình đổi thì Compose tạo lại container nginx
NGINX_CONF_HASH="$(cat "$NGINX_SRC"/*.conf | sha256sum | cut -c1-12)"
export NGINX_CONF_DIR NGINX_CONF_HASH

log_history() {
  echo "$(date '+%F %T') $*" >> "$HISTORY"
}

# Mỗi lần triển khai ghi một dòng số liệu (giây) để phục vụ phần đo đạc
log_metrics() {  # $1 kết quả, $2 kéo image, $3 khởi động + health check, $4 rollback, $5 tổng
  if [ ! -f "$METRICS" ]; then
    echo "thoi_gian,moi_truong,tag,ket_qua,keo_image_s,khoi_dong_health_s,rollback_s,tong_s" > "$METRICS"
  fi
  echo "$(date '+%F %T'),$ENV_NAME,$TAG,$1,$2,$3,$4,$5" >> "$METRICS"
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

echo "== [$ENV_NAME] Bắt đầu triển khai image tag $TAG lúc $(date '+%F %T')"
echo "== Project $COMPOSE_PROJECT, cổng $APP_PORT, thư mục $DEPLOY_DIR"
echo "== Phiên bản đang chạy trước đó: ${PREV_TAG:-chưa có}"

export IMAGE_TAG="$TAG"

# Kiểm tra cú pháp cấu hình nginx mới trong một container tạm trước khi đụng tới môi trường đang chạy
echo "== Kiểm tra cấu hình nginx"
if ! NGINX_CONF_DIR="$NGINX_SRC" compose run --rm --no-deps -T --entrypoint nginx nginx -t; then
  echo "Cấu hình nginx không hợp lệ, không triển khai"
  set_status invalid_config
  exit 1
fi
mkdir -p "$NGINX_CONF_DIR"
rm -f "$NGINX_CONF_DIR"/*.conf
cp "$NGINX_SRC"/*.conf "$NGINX_CONF_DIR"/

echo "== Kéo image từ GHCR"
T0=$SECONDS
compose pull --quiet app
PULL_S=$((SECONDS - T0))
echo "== Kéo image xong sau ${PULL_S}s"

echo "== Khởi động và health check phiên bản mới"
T0=$SECONDS
if start_and_check "$TAG"; then
  START_S=$((SECONDS - T0))
  echo "$TAG" > "$DEPLOY_DIR/current_tag"
  log_history "OK $TAG"
  set_status ok
  # Xóa image không còn tag (giữ image cũ còn tag để có thể rollback)
  docker image prune -f > /dev/null || true
  log_metrics ok "$PULL_S" "$START_S" "" "$SECONDS"
  echo "== Khởi động + health check mất ${START_S}s"
  echo "== Triển khai thành công $TAG lên $ENV_NAME, tổng thời gian ${SECONDS}s"
  exit 0
fi

START_S=$((SECONDS - T0))
echo "== Phiên bản $TAG KHÔNG đạt health check sau ${START_S}s"
echo "== Log 30 dòng cuối của container app:"
compose logs --tail 30 app || true
echo "== Log 5 dòng cuối của nginx:"
compose logs --tail 5 nginx || true

if [ -z "$PREV_TAG" ] || [ "$PREV_TAG" = "$TAG" ]; then
  log_history "FAIL $TAG (không có phiên bản cũ để rollback)"
  set_status fail_no_previous
  log_metrics fail_no_previous "$PULL_S" "$START_S" "" "$SECONDS"
  echo "== Không có phiên bản cũ để rollback"
  exit 1
fi

echo "== ROLLBACK về phiên bản $PREV_TAG"
T_RB=$SECONDS
if start_and_check "$PREV_TAG"; then
  RB_S=$((SECONDS - T_RB))
  log_history "FAIL $TAG -> ROLLBACK $PREV_TAG OK"
  set_status rollback_ok
  log_metrics rollback_ok "$PULL_S" "$START_S" "$RB_S" "$SECONDS"
  echo "== Rollback thành công sau ${RB_S}s, đang chạy lại $PREV_TAG"
  echo "== Tổng thời gian ${SECONDS}s. Triển khai $TAG lên $ENV_NAME thất bại."
  exit 1
fi

RB_S=$((SECONDS - T_RB))
log_history "FAIL $TAG -> ROLLBACK $PREV_TAG FAIL"
set_status rollback_fail
log_metrics rollback_fail "$PULL_S" "$START_S" "$RB_S" "$SECONDS"
echo "== ROLLBACK CŨNG THẤT BẠI, cần xử lý thủ công"
exit 2
