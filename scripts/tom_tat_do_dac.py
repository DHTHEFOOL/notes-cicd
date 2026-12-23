"""Tổng hợp kết quả đo đạc thành bảng Markdown (in ra stdout, workflow ghi vào job summary).

Cách dùng:
  python3 scripts/tom_tat_do_dac.py build ket-qua-build.csv [trivy-<cấu hình>.json ...]
  python3 scripts/tom_tat_do_dac.py trien-khai ket-qua-trien-khai.csv
  python3 scripts/tom_tat_do_dac.py do-tre ket-qua-do-tre.csv
"""
import csv
import json
import os
import statistics
import sys


def thong_ke(gia_tri):
    """Trung bình, độ lệch chuẩn (mẫu), nhỏ nhất, lớn nhất."""
    tb = statistics.mean(gia_tri)
    dlc = statistics.stdev(gia_tri) if len(gia_tri) > 1 else 0.0
    return tb, dlc, min(gia_tri), max(gia_tri)


def dong(*cot):
    return "| " + " | ".join(str(c) for c in cot) + " |"


def tom_tat_build(duong_dan_csv, tep_trivy):
    with open(duong_dan_csv, encoding="utf-8") as f:
        hang = list(csv.DictReader(f))
    print("## Thời gian build và kích thước image\n")
    print(dong("Cấu hình", "Kiểu build", "Số lần", "Trung bình (s)", "Độ lệch chuẩn (s)",
               "Nhỏ nhất (s)", "Lớn nhất (s)", "Kích thước (MB)"))
    print(dong(*["---"] * 8))
    nhom = {}
    for h in hang:
        nhom.setdefault((h["cau_hinh"], h["kieu_build"]), []).append(h)
    for (cau_hinh, kieu), ds in nhom.items():
        tb, dlc, nho, lon = thong_ke([float(h["thoi_gian_build_s"]) for h in ds])
        print(dong(cau_hinh, kieu, len(ds), f"{tb:.1f}", f"{dlc:.1f}", f"{nho:.1f}", f"{lon:.1f}",
                   ds[-1]["kich_thuoc_mb"]))

    if tep_trivy:
        print("\n## Lỗ hổng CRITICAL/HIGH trong image (kể cả lỗ hổng chưa có bản vá)\n")
        print(dong("Image", "CRITICAL", "HIGH", "Có bản vá", "Chưa có bản vá"))
        print(dong(*["---"] * 5))
        for tep in tep_trivy:
            with open(tep, encoding="utf-8") as f:
                du_lieu = json.load(f)
            ds = [v for r in du_lieu.get("Results") or [] for v in r.get("Vulnerabilities") or []]
            critical = sum(1 for v in ds if v.get("Severity") == "CRITICAL")
            high = sum(1 for v in ds if v.get("Severity") == "HIGH")
            co_va = sum(1 for v in ds if v.get("FixedVersion"))
            ten = os.path.basename(tep).removeprefix("trivy-").removesuffix(".json")
            print(dong(ten, critical, high, co_va, len(ds) - co_va))


def tom_tat_trien_khai(duong_dan_csv):
    with open(duong_dan_csv, encoding="utf-8") as f:
        hang = list(csv.DictReader(f))
    print("## Thời gian triển khai và rollback trên staging\n")
    print(dong("Kết quả", "Số lần", "Chỉ số", "Trung bình (s)", "Độ lệch chuẩn (s)",
               "Nhỏ nhất (s)", "Lớn nhất (s)"))
    print(dong(*["---"] * 7))
    cot = [("keo_image_s", "Kéo image"), ("khoi_dong_health_s", "Khởi động + health check"),
           ("rollback_s", "Rollback"), ("tong_s", "Tổng script")]
    nhom = {}
    for h in hang:
        nhom.setdefault(h["ket_qua"], []).append(h)
    for ket_qua, ds in nhom.items():
        for ten_cot, nhan in cot:
            gia_tri = [float(h[ten_cot]) for h in ds if h[ten_cot] != ""]
            if not gia_tri:
                continue
            tb, dlc, nho, lon = thong_ke(gia_tri)
            print(dong(ket_qua, len(gia_tri), nhan, f"{tb:.1f}", f"{dlc:.1f}", f"{nho:.0f}", f"{lon:.0f}"))
    print("\n## Số liệu từng lần\n")
    print(dong(*hang[0].keys()) if hang else "(không có dữ liệu)")
    if hang:
        print(dong(*["---"] * len(hang[0])))
        for h in hang:
            print(dong(*h.values()))


def tom_tat_do_tre(duong_dan_csv):
    with open(duong_dan_csv, encoding="utf-8") as f:
        hang = list(csv.DictReader(f))
    print("## Độ trễ một yêu cầu /health trên staging: qua nginx và gọi thẳng app\n")
    print(dong("Đường đi", "Số yêu cầu", "HTTP 200", "Trung bình (ms)", "Độ lệch chuẩn (ms)",
               "Trung vị (ms)", "P95 (ms)", "Nhỏ nhất (ms)", "Lớn nhất (ms)"))
    print(dong(*["---"] * 9))
    nhom = {}
    for h in hang:
        nhom.setdefault(h["duong_di"], []).append(h)
    trung_binh = {}
    for duong_di, ds in nhom.items():
        dat = [float(h["thoi_gian_ms"]) for h in ds if h["ma_http"] == "200"]
        if not dat:
            print(dong(duong_di, len(ds), 0, "", "", "", "", "", ""))
            continue
        tb, dlc, nho, lon = thong_ke(dat)
        trung_binh[duong_di] = tb
        p95 = statistics.quantiles(dat, n=20, method="inclusive")[18] if len(dat) > 1 else dat[0]
        print(dong(duong_di, len(ds), len(dat), f"{tb:.2f}", f"{dlc:.2f}", f"{statistics.median(dat):.2f}",
                   f"{p95:.2f}", f"{nho:.2f}", f"{lon:.2f}"))
    if "qua_nginx" in trung_binh and "truc_tiep" in trung_binh:
        them = trung_binh["qua_nginx"] - trung_binh["truc_tiep"]
        print(f"\nNginx thêm trung bình {them:.2f} ms mỗi yêu cầu.")


def main():
    che_do = {"build", "trien-khai", "do-tre"}
    if len(sys.argv) < 3 or sys.argv[1] not in che_do:
        print(__doc__)
        sys.exit(1)
    if sys.argv[1] == "build":
        tom_tat_build(sys.argv[2], sys.argv[3:])
    elif sys.argv[1] == "trien-khai":
        tom_tat_trien_khai(sys.argv[2])
    else:
        tom_tat_do_tre(sys.argv[2])


if __name__ == "__main__":
    main()
