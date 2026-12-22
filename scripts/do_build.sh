#!/usr/bin/env bash
# Đo thời gian build và kích thước image (chạy trên runner GitHub, job build của do-dac.yml).
#
# Cách dùng: bash scripts/do_build.sh <multi|single|single-full>
#   multi        Dockerfile chính (multi-stage, python:3.12-slim)
#   single       do-dac/Dockerfile.single (một giai đoạn, python:3.12-slim)
#   single-full  do-dac/Dockerfile.single-full (một giai đoạn, python:3.12 đầy đủ)
#
# Mỗi cấu hình đo SO_LAN lần (mặc định 5):
#   khong_cache  build từ đầu như runner mới: trước mỗi lần xóa toàn bộ bộ đệm build và image,
#                nên phải tải lại image gốc và cài lại thư viện
#   co_cache     (chỉ với multi) đổi mã ứng dụng rồi build lại, các lớp cài thư viện lấy từ
#                bộ đệm; giống lần push chỉ sửa code, không đổi requirements.txt
# Mỗi lần ghi một dòng vào $OUT (CSV); image cuối cùng giữ tag do-dac:<cấu hình> để quét lỗ hổng.
set -euo pipefail

CAU_HINH="${1:?Cách dùng: do_build.sh <multi|single|single-full>}"
N="${SO_LAN:-5}"
OUT="${OUT:-ket-qua-build.csv}"

case "$CAU_HINH" in
  multi)       DF="Dockerfile" ;;
  single)      DF="do-dac/Dockerfile.single" ;;
  single-full) DF="do-dac/Dockerfile.single-full" ;;
  *) echo "Cấu hình không hợp lệ: $CAU_HINH"; exit 1 ;;
esac
if ! [[ "$N" =~ ^([1-9]|10)$ ]]; then
  echo "SO_LAN phải là số từ 1 đến 10, nhận được: '$N'"
  exit 1
fi

TAG="do-dac:$CAU_HINH"
DANH_DAU="app/_do_dac_lan.txt"   # tệp tạm trên runner để mô phỏng việc sửa mã ứng dụng
trap 'rm -f "$DANH_DAU"' EXIT

if [ ! -f "$OUT" ]; then
  echo "cau_hinh,kieu_build,lan,thoi_gian_build_s,kich_thuoc_mb" > "$OUT"
fi

xoa_bo_dem() {
  docker builder prune -af > /dev/null
  docker image prune -af > /dev/null
}

build_mot_lan() {  # $1 kiểu build, $2 lần, phần còn lại: tham số thêm cho docker build
  local kieu="$1" lan="$2"
  shift 2
  local t0 t1 giay mb
  t0=$(date +%s.%N)
  docker build -q -f "$DF" -t "$TAG" "$@" . > /dev/null
  t1=$(date +%s.%N)
  giay=$(awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.1f", b - a }')
  mb=$(docker image inspect -f '{{.Size}}' "$TAG" | awk '{ printf "%.1f", $1 / 1000000 }')
  echo "$CAU_HINH,$kieu,$lan,$giay,$mb" | tee -a "$OUT"
}

for i in $(seq 1 "$N"); do
  xoa_bo_dem
  build_mot_lan khong_cache "$i" --no-cache
done

if [ "$CAU_HINH" = "multi" ]; then
  for i in $(seq 1 "$N"); do
    echo "lan $i $(date +%s%N)" > "$DANH_DAU"
    build_mot_lan co_cache "$i"
  done
fi
