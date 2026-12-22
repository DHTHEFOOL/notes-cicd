#!/usr/bin/env bash
# Gửi thông báo kết quả pipeline lên Discord qua webhook (chạy trong GitHub Actions).
#   MODE=staging_ready  staging đã cập nhật xong, production đang chờ duyệt
#   MODE=final          kết quả cuối cùng của cả lần chạy
# Mọi giá trị (kể cả nội dung commit) do workflow truyền qua biến môi trường.
set -euo pipefail

if [ -z "${WEBHOOK:-}" ]; then
  echo "::warning::Chưa có secret DISCORD_WEBHOOK_URL, bỏ qua thông báo"
  exit 0
fi

MODE="${MODE:-final}"
TEST="${TEST:-}"
BUILD="${BUILD:-}"
STAGING="${STAGING:-}"
STAGING_STATUS="${STAGING_STATUS:-}"
PRODUCTION="${PRODUCTION:-}"
PRODUCTION_STATUS="${PRODUCTION_STATUS:-}"
TAG="${TAG:-}"
BRANCH="${BRANCH:-}"
ACTOR="${ACTOR:-}"
EVENT="${EVENT:-}"
RUN_NO="${RUN_NO:-}"
RUN_URL="${RUN_URL:-}"
COMMIT_MSG="${COMMIT_MSG:-}"

RED=15158332; GREEN=3066993; ORANGE=15105570; BLUE=3447003; GREY=9807270; YELLOW=15844367

# Tiêu đề và màu theo status do deploy.sh ghi ra ($1 = tên môi trường)
deploy_failure() {
  case "$2" in
    rollback_ok)      TITLE="↩️ $1: phiên bản mới lỗi, đã tự rollback về phiên bản trước"; COLOR=$ORANGE ;;
    rollback_fail)    TITLE="🚨 $1: phiên bản mới lỗi và rollback thất bại, cần xử lý thủ công"; COLOR=$RED ;;
    fail_no_previous) TITLE="❌ $1: phiên bản mới lỗi, không có phiên bản cũ để rollback"; COLOR=$RED ;;
    invalid_tag)      TITLE="❌ Tag image không hợp lệ, không triển khai"; COLOR=$RED ;;
    *)                TITLE="❌ Thất bại ở bước triển khai $1"; COLOR=$RED ;;
  esac
}

if [ "$MODE" = "staging_ready" ]; then
  TITLE="🟡 Staging đã cập nhật, chờ duyệt để triển khai production"; COLOR=$YELLOW
  RESULTS="staging: ${STAGING:-success} | production: chờ duyệt"
else
  RESULTS="test: $TEST | build: $BUILD | staging: $STAGING | production: $PRODUCTION"
  if [ "$TEST" = "failure" ]; then
    TITLE="❌ Thất bại ở job test (lint hoặc test)"; COLOR=$RED
  elif [ "$BUILD" = "failure" ]; then
    TITLE="❌ Thất bại ở job build (build, quét Trivy hoặc push)"; COLOR=$RED
  elif [ "$STAGING" = "failure" ]; then
    deploy_failure "Staging" "$STAGING_STATUS"
    if [ "$STAGING_STATUS" = "rollback_ok" ]; then
      TITLE="$TITLE; production giữ nguyên"
    fi
  elif [ "$PRODUCTION" = "success" ]; then
    TITLE="✅ Đã triển khai lên production"; COLOR=$GREEN
  elif [ "$PRODUCTION" = "failure" ] && [ -z "$PRODUCTION_STATUS" ]; then
    TITLE="❌ Production không được triển khai (bị từ chối duyệt hoặc lỗi trước khi chạy script)"; COLOR=$RED
  elif [ "$PRODUCTION" = "failure" ]; then
    deploy_failure "Production" "$PRODUCTION_STATUS"
  elif [[ " $TEST $BUILD $STAGING $PRODUCTION " == *" cancelled "* ]]; then
    TITLE="⏹️ Lần chạy đã bị hủy"; COLOR=$GREY
  else
    TITLE="✅ CI đạt, không triển khai (nhánh $BRANCH)"; COLOR=$BLUE
  fi
fi

MSG="${COMMIT_MSG%%$'\n'*}"   # chỉ lấy dòng đầu của commit
MSG="${MSG:-(chạy tay, không có commit mới)}"
# shellcheck disable=SC2016 # dấu ` là định dạng code của Discord, cố ý để nguyên
DESC=$(printf 'Lần chạy #%s (%s) trên nhánh %s, người chạy: %s\nImage: `%s`\nCommit: %s\n%s' \
  "$RUN_NO" "$EVENT" "$BRANCH" "$ACTOR" "${TAG:0:7}" "${MSG:0:100}" "$RESULTS")

# allowed_mentions rỗng: nội dung commit có @everyone cũng không ping ai
PAYLOAD=$(jq -n --arg title "$TITLE" --arg desc "$DESC" --arg url "$RUN_URL" --argjson color "$COLOR" \
  '{username: "notes-cicd", allowed_mentions: {parse: []},
    embeds: [{title: $title, description: $desc, url: $url, color: $color}]}')

if curl -fsS -H "Content-Type: application/json" -d "$PAYLOAD" "$WEBHOOK"; then
  echo "Đã gửi thông báo Discord: $TITLE"
else
  echo "::warning::Gửi thông báo Discord thất bại"
fi
