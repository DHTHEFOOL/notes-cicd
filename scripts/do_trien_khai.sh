#!/usr/bin/env bash
# Đo thời gian triển khai và rollback trên STAGING (chạy trên máy chủ, job trien-khai của do-dac.yml).
# Dùng lại deploy/deploy.sh nên mỗi lần chạy, deploy.sh tự ghi một dòng vào deploy_metrics.csv:
#   1. Triển khai SO_LAN lần, luân phiên hai image tốt TAG_CU và TAG_MOI
#      (tag đổi sau mỗi lần nên lần nào container app cũng được tạo lại)
#   2. Triển khai SO_LAN lần image lỗi TAG_LOI: deploy.sh phát hiện lỗi rồi rollback
#   3. Triển khai lại TAG_MOI để staging chạy đúng phiên bản hiện tại (không tính vào kết quả)
# Các dòng số liệu của bước 1 và 2 được chép ra $OUT (CSV) để tổng hợp.
set -euo pipefail

N="${SO_LAN:-5}"
OUT="${OUT:-ket-qua-trien-khai.csv}"
: "${TAG_MOI:?Thiếu TAG_MOI}" "${TAG_CU:?Thiếu TAG_CU}" "${TAG_LOI:?Thiếu TAG_LOI}"
if ! [[ "$N" =~ ^([1-9]|10)$ ]]; then
  echo "SO_LAN phải là số từ 1 đến 10, nhận được: '$N'"
  exit 1
fi
if [ "$TAG_MOI" = "$TAG_CU" ]; then
  echo "TAG_CU phải khác commit hiện tại để lần triển khai nào cũng tạo lại container"
  exit 1
fi

export ENV_NAME=staging COMPOSE_PROJECT=notes-staging APP_PORT=8001
export DEPLOY_DIR="$HOME/notes-deploy-staging"
METRICS="$DEPLOY_DIR/deploy_metrics.csv"
DEPLOY="deploy/deploy.sh"

so_dong_dau=$(wc -l < "$METRICS" 2>/dev/null || echo 0)

for i in $(seq 1 "$N"); do
  if (( i % 2 == 1 )); then tag="$TAG_CU"; else tag="$TAG_MOI"; fi
  echo "::group::Triển khai lần $i/$N: $tag"
  bash "$DEPLOY" "$tag"
  echo "::endgroup::"
done

for i in $(seq 1 "$N"); do
  echo "::group::Rollback lần $i/$N: triển khai image lỗi $TAG_LOI"
  rc=0
  bash "$DEPLOY" "$TAG_LOI" || rc=$?
  echo "::endgroup::"
  # Mong đợi mã 1 (lỗi, đã rollback); 0 hoặc 2 là bất thường thì dừng đo
  if [ "$rc" -ne 1 ]; then
    echo "::error::Lần rollback $i trả mã $rc thay vì 1, dừng đo"
    exit 1
  fi
done

so_dong_cuoi=$(wc -l < "$METRICS")
bat_dau=$((so_dong_dau + 1))
if [ "$bat_dau" -lt 2 ]; then bat_dau=2; fi   # dòng 1 là tiêu đề cột
{
  head -n 1 "$METRICS"
  sed -n "${bat_dau},${so_dong_cuoi}p" "$METRICS"
} > "$OUT"
echo "Đã ghi $((so_dong_cuoi - so_dong_dau)) dòng số liệu vào $OUT"

echo "::group::Đưa staging về phiên bản hiện tại $TAG_MOI"
bash "$DEPLOY" "$TAG_MOI"
echo "::endgroup::"
