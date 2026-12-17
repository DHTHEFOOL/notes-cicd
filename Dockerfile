# ---------- Giai đoạn 1: cài thư viện ----------
FROM python:3.12-slim AS builder

WORKDIR /build
COPY requirements.txt .
# Cài vào thư mục riêng /install để giai đoạn 2 chỉ copy phần cần thiết
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ---------- Giai đoạn 2: image chạy ứng dụng ----------
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# Cài bản vá bảo mật Debian cho các gói có sẵn trong image gốc: tuần 6 Trivy phát hiện
# 11 lỗ hổng mức HIGH đã có bản vá (glibc, OpenSSL, zstd, shadow-utils)
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/*

# Không chạy ứng dụng bằng root
RUN useradd --create-home --uid 1000 appuser

COPY --from=builder /install /usr/local
COPY app ./app

USER appuser
EXPOSE 8000

# Docker tự kiểm tra /health (python:slim không có curl nên dùng Python)
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=2).status == 200 else 1)"

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
