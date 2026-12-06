# Notes CI/CD

Đề tài Project 1: Xây dựng hệ thống CI/CD tự động, bảo mật và có đo đạc hiệu năng cho ứng dụng REST API quản lý ghi chú (FastAPI + PostgreSQL).

Ứng dụng chỉ đóng vai trò đối tượng triển khai; trọng tâm là pipeline CI/CD.

## Chạy trên máy (Windows, PowerShell)

```powershell
# 1. Chỉ bật PostgreSQL bằng Docker
docker compose up -d db

# 2. Tạo môi trường ảo và cài thư viện
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements-dev.txt

# 3. Tạo file cấu hình
copy .env.example .env

# 4. Chạy ứng dụng
uvicorn app.main:app --reload
```

Mở http://localhost:8000/health (kết quả mong đợi: `{"status":"ok","database":"connected"}`) và http://localhost:8000/docs.

## API ghi chú

| Phương thức | Đường dẫn | Mô tả |
|---|---|---|
| POST | `/notes` | Tạo ghi chú (`title` bắt buộc, `content` tùy chọn) |
| GET | `/notes?skip=0&limit=100` | Danh sách ghi chú |
| GET | `/notes/{id}` | Xem một ghi chú |
| PUT | `/notes/{id}` | Sửa ghi chú |
| DELETE | `/notes/{id}` | Xóa ghi chú |

## Chạy test

Test cần PostgreSQL đang chạy (`docker compose up -d db`). Test dùng database kiểm thử riêng `notes_test` (tự tạo nếu chưa có), nên không ảnh hưởng dữ liệu trong database `notes`. Có thể đổi bằng biến môi trường `TEST_DATABASE_URL`.

```powershell
pytest -v
```

Kiểm tra lint và độ phủ test:

```powershell
flake8 app tests
pytest -v --cov=app --cov-report=term-missing
```

## Chạy toàn bộ bằng Docker Compose

```powershell
docker compose up -d --build
docker compose ps          # notes-app phải ở trạng thái healthy
docker images notes-api    # xem kích thước image multi-stage
```

Mở http://localhost:8000/docs. Tắt: `docker compose down` (thêm `-v` để xóa luôn dữ liệu).

## Triển khai (CD) lên máy ảo

Pipeline `.github/workflows/ci-cd.yml` gồm 3 job chạy nối tiếp: `test` → `build` → `deploy`. Job trước lỗi thì job sau không chạy.

- `test`: flake8, pytest kèm coverage (GitHub-hosted runner).
- `build`: build image và push lên `ghcr.io/dhthefool/notes-api:<commit hash>`.
- `deploy`: chỉ chạy khi push lên `main`, trên self-hosted runner (nhãn `notes-vm`) cài trong máy ảo Ubuntu (VirtualBox). Runner kéo image từ GHCR, chạy `deploy/docker-compose.prod.yml`, rồi gọi `/health` (`deploy/healthcheck.sh`). Health check không đạt thì job thất bại.

Trên máy chủ cần file `~/notes-deploy/.env` (không commit) chứa:

```
POSTGRES_PASSWORD=<mật khẩu chỉ gồm chữ và số>
```

Triển khai thủ công một phiên bản trên máy chủ: `bash deploy/deploy.sh <commit hash>`. Phiên bản đang chạy tốt được ghi ở `~/notes-deploy/current_tag`, lịch sử ở `~/notes-deploy/deploy_history.log`.

### Rollback tự động

Nếu phiên bản mới không đạt health check, `deploy.sh` in log của container app, chạy lại phiên bản trong `current_tag` và health check lần nữa. Job deploy vẫn báo thất bại để biết bản mới bị lỗi.

| Mã thoát | Ý nghĩa |
|---|---|
| 0 | Triển khai thành công |
| 1 | Bản mới lỗi, đã rollback về bản cũ (hoặc không có bản cũ) |
| 2 | Bản mới lỗi và rollback cũng lỗi, cần xử lý thủ công |

### Triển khai một phiên bản cụ thể

Tab **Actions → CI/CD → Run workflow** (nhánh `main`), điền `image_tag` là commit hash của image đã có trên GHCR. Để trống thì triển khai commit hiện tại.

## Tiến độ

- [x] Tuần 1: môi trường, khung ứng dụng, workflow đầu tiên
- [x] Tuần 2: API CRUD ghi chú, unit test, Dockerfile multi-stage, Docker Compose
- [x] Tuần 3: pipeline CI (lint flake8, coverage, build và push image lên GHCR, cache)
- [x] Tuần 4: triển khai tự động (CD) lên máy ảo VirtualBox qua self-hosted runner, health check sau triển khai
