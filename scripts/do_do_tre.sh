#!/usr/bin/env bash
# Đo độ trễ của một yêu cầu /health trên STAGING theo hai đường (chạy trên máy chủ, job trien-khai):
#   qua_nginx  máy chủ -> container nginx -> container app
#   truc_tiep  máy chủ -> container app (bỏ qua nginx)
# Cả hai đường gọi thẳng địa chỉ IP của container trong mạng Docker, nên chênh lệch giữa hai
# đường chính là phần nginx thêm vào. Hai đường được gọi xen kẽ để điều kiện máy như nhau;
# mỗi yêu cầu cách nhau 0,1 giây (khoảng 5 yêu cầu/giây qua nginx, dưới giới hạn 10/giây).
# Cách dùng: bash scripts/do_do_tre.sh   (SO_YEU_CAU mặc định 100, OUT mặc định ket-qua-do-tre.csv)
set -euo pipefail

N="${SO_YEU_CAU:-100}"
OUT="${OUT:-ket-qua-do-tre.csv}"
PROJECT="notes-staging"

if ! [[ "$N" =~ ^[1-9][0-9]{0,2}$ ]]; then
  echo "SO_YEU_CAU phải là số từ 1 đến 999, nhận được: '$N'"
  exit 1
fi

ip_container() {  # $1 tên service trong project staging
  docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "${PROJECT}-$1-1"
}

IP_NGINX="$(ip_container nginx)"
IP_APP="$(ip_container app)"
if [ -z "$IP_NGINX" ] || [ -z "$IP_APP" ]; then
  echo "Không lấy được địa chỉ IP của container nginx hoặc app trên staging"
  exit 1
fi
URL_QUA_NGINX="http://${IP_NGINX}/health"
URL_TRUC_TIEP="http://${IP_APP}:8000/health"
echo "qua_nginx: $URL_QUA_NGINX"
echo "truc_tiep: $URL_TRUC_TIEP"

# Cả hai đường phải trả 200 trước khi đo
for url in "$URL_QUA_NGINX" "$URL_TRUC_TIEP"; do
  ma="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$url" || true)"
  if [ "$ma" != "200" ]; then
    echo "$url trả HTTP $ma, dừng đo"
    exit 1
  fi
done

echo "duong_di,lan,thoi_gian_ms,ma_http" > "$OUT"

do_mot_lan() {  # $1 tên đường đi, $2 lần, $3 url
  local ket_qua ma giay ms
  ket_qua="$(curl -s -o /dev/null -w '%{http_code} %{time_total}' --max-time 3 "$3" || true)"
  ma="${ket_qua%% *}"
  giay="${ket_qua##* }"
  ms="$(awk -v t="$giay" 'BEGIN { printf "%.2f", t * 1000 }')"
  echo "$1,$2,$ms,$ma" >> "$OUT"
}

for i in $(seq 1 "$N"); do
  do_mot_lan qua_nginx "$i" "$URL_QUA_NGINX"
  sleep 0.1
  do_mot_lan truc_tiep "$i" "$URL_TRUC_TIEP"
  sleep 0.1
done

echo "Đã ghi $((N * 2)) dòng số liệu vào $OUT"
