# Notes CI/CD

Đề tài Project 1: Xây dựng hệ thống CI/CD tự động, bảo mật và có đo đạc hiệu năng cho ứng dụng REST API quản lý ghi chú (FastAPI + PostgreSQL).

Ứng dụng chỉ đóng vai trò đối tượng triển khai; trọng tâm là pipeline CI/CD.

## Sơ đồ pipeline

```mermaid
flowchart LR
    dev([git push])
    subgraph GH["GitHub Actions, runner GitHub"]
        test["test<br/>flake8, pytest + coverage"]
        build["build<br/>build image, quét Trivy"]
    end
    ghcr[("GHCR<br/>notes-api:commit")]
    subgraph VM["Máy chủ: máy ảo Ubuntu, self-hosted runner"]
        stg["deploy-staging<br/>cổng 8001"]
        prod["deploy-production<br/>cổng 8000"]
    end
    duyet{"Duyệt thủ công<br/>GitHub Environments"}
    dung(["Reject: production giữ nguyên"])
    d1[/"Discord: staging xong, chờ duyệt"/]
    d2[/"Discord: kết quả cuối"/]

    dev --> test --> build
    build -->|"không có lỗ hổng CRITICAL/HIGH đã có bản vá"| ghcr
    ghcr --> stg
    stg -->|"health check đạt"| duyet
    stg -.->|"health check lỗi: rollback"| stg
    duyet -->|Approve| prod
    duyet -->|Reject| dung
    prod -.->|"health check lỗi: rollback"| prod
    stg --> d1
    prod --> d2
```

| Job | Chạy ở | Chạy khi | Việc làm |
|---|---|---|---|
| `test` | runner GitHub | mọi lần push, chạy tay | flake8, pytest với PostgreSQL thật, đo coverage |
| `build` | runner GitHub | `test` đạt | build image (cache GitHub Actions), quét Trivy, push lên GHCR khi là sự kiện push |
| `deploy-staging` | máy chủ (`notes-vm`) | `build` đạt, nhánh `main` | triển khai lên staging, health check, rollback nếu lỗi |
| `deploy-production` | máy chủ (`notes-vm`) | staging đạt và được duyệt | triển khai lên production, health check, rollback nếu lỗi |
| `notify-staging` | runner GitHub | staging đạt | báo Discord: staging đã cập nhật, production chờ duyệt |
| `notify` | runner GitHub | luôn chạy | báo Discord kết quả cuối của lần chạy |

## Cấu trúc thư mục

```
app/                         ứng dụng FastAPI (API ghi chú, /health)
tests/                       unit test (pytest)
Dockerfile                   image multi-stage, chạy bằng user thường
docker-compose.yml           chạy thử trên máy phát triển
deploy/deploy.sh             triển khai, health check, rollback, ghi số liệu
deploy/healthcheck.sh        gọi /health tối đa 30 lần, cách nhau 2 giây
deploy/docker-compose.prod.yml   compose trên máy chủ (dùng chung cho staging và production)
deploy/nginx/notes.conf      cấu hình nginx (reverse proxy trước ứng dụng)
scripts/notify_discord.sh    gửi thông báo Discord
scripts/do_build.sh, scripts/do_trien_khai.sh, scripts/do_do_tre.sh, scripts/tom_tat_do_dac.py   đo đạc hiệu năng
do-dac/                      Dockerfile một giai đoạn, chỉ dùng để so sánh khi đo đạc
.github/workflows/ci-cd.yml  pipeline CI/CD
.github/workflows/do-dac.yml workflow đo đạc (chạy tay)
```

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
flake8 app tests
pytest -v --cov=app --cov-report=term-missing
```

## Chạy toàn bộ bằng Docker Compose

```powershell
docker compose up -d --build
docker compose ps          # notes-app phải ở trạng thái healthy
docker images notes-api    # xem kích thước image multi-stage
```

Tắt: `docker compose down` (thêm `-v` để xóa luôn dữ liệu).

## Máy chủ triển khai

Máy chủ là máy ảo Ubuntu Server trong VirtualBox, cài Docker và GitHub Actions self-hosted runner (nhãn `notes-vm`). Hai môi trường chạy song song, dùng chung `deploy/docker-compose.prod.yml` nhưng khác tên project Compose, nên container, mạng và volume dữ liệu tách riêng:

| | Staging | Production |
|---|---|---|
| Thư mục cấu hình | `~/notes-deploy-staging` | `~/notes-deploy` |
| Tên project Compose | `notes-staging` | `notes` |
| Cổng trên máy ảo (nginx) | 8001 | 8000 |
| Địa chỉ từ Windows (chuyển cổng VirtualBox) | http://localhost:8081 | http://localhost:8080 |
| Triển khai | tự động sau `build` | sau khi được duyệt |

Mỗi môi trường gồm ba container: `db` (PostgreSQL), `app` (FastAPI) và `nginx` (reverse proxy). Chỉ nginx mở cổng ra máy ảo; app không mở cổng, chỉ nhận kết nối từ nginx qua mạng Docker của môi trường (`http://app:8000`). Cấu hình nginx ở `deploy/nginx/notes.conf`: ẩn phiên bản nginx, thêm header bảo mật, giới hạn 10 yêu cầu/giây cho mỗi địa chỉ nguồn (vượt quá trả HTTP 429), chuyển tiếp `X-Forwarded-For`, `X-Real-IP`.

Mỗi thư mục cấu hình cần file `.env` (không commit, quyền 600) chứa:

```
POSTGRES_PASSWORD=<mật khẩu chỉ gồm chữ và số>
```

SSH vào máy ảo: `ssh -p 2222 huy@127.0.0.1`.

### Duyệt trước khi lên production

Môi trường `production` (Settings → Environments) đặt **Required reviewers**, chỉ cho nhánh `main`. Khi staging đạt, job `deploy-production` dừng ở trạng thái **Waiting**; vào lần chạy, bấm **Review deployments** → **Approve and deploy** (hoặc **Reject** để dừng, production giữ nguyên).

### Triển khai, health check và rollback

`deploy/deploy.sh <commit hash>` kiểm tra cấu hình nginx (`nginx -t` trong container tạm) rồi chép vào thư mục của môi trường, kéo image từ GHCR, chạy Compose, gọi `/health` qua nginx. Không đạt thì in log container, chạy lại phiên bản trong `current_tag` và health check lần nữa. Chọn môi trường bằng biến `ENV_NAME`, `DEPLOY_DIR`, `COMPOSE_PROJECT`, `APP_PORT` (mặc định là production).

| Mã thoát | Ý nghĩa |
|---|---|
| 0 | Triển khai thành công |
| 1 | Bản mới lỗi, đã rollback về bản cũ (hoặc không có bản cũ) |
| 2 | Bản mới lỗi và rollback cũng lỗi, cần xử lý thủ công |

Trong mỗi thư mục cấu hình: `current_tag` (phiên bản đang chạy tốt), `deploy_history.log` (lịch sử), `deploy_metrics.csv` (thời gian kéo image, khởi động + health check, rollback, tổng của từng lần triển khai), `nginx/` (bản cấu hình nginx môi trường đang dùng; staging lấy commit mới không làm đổi cấu hình của production).

Triển khai một phiên bản cụ thể: **Actions → CI/CD → Run workflow** (nhánh `main`), điền `image_tag` là commit hash của image đã có trên GHCR; để trống thì triển khai commit hiện tại.

### Bảo mật trong pipeline

- Image được quét bằng Trivy trước khi push; có lỗ hổng CRITICAL/HIGH đã có bản vá thì dừng, không push, không triển khai.
- Mọi action được ghim theo commit SHA đầy đủ (số phiên bản ghi ở chú thích).
- `GITHUB_TOKEN` chỉ cấp quyền cần thiết cho từng job; webhook Discord lưu trong GitHub Secrets.
- Giá trị nhập từ người dùng (`image_tag`, nội dung commit) đi qua biến môi trường, không chèn trực tiếp vào lệnh; `deploy.sh` chỉ nhận tag dạng hex.
- Container chạy bằng user thường; mật khẩu database của mỗi môi trường nằm trong `.env` trên máy chủ.
- Ứng dụng không mở cổng trực tiếp, mọi yêu cầu đi qua nginx (giới hạn tốc độ, header bảo mật, không lộ phiên bản).

## Đo đạc hiệu năng

**Actions → Do dac → Run workflow** (nhánh `main`):

- `build` (runner GitHub): đo thời gian build khi không có bộ đệm và khi có bộ đệm (chỉ đổi mã ứng dụng), kích thước image và số lỗ hổng CRITICAL/HIGH của ba kiểu Dockerfile: multi-stage (`Dockerfile`), một giai đoạn trên `python:3.12-slim`, một giai đoạn trên `python:3.12` đầy đủ.
- `trien-khai` (máy chủ): triển khai luân phiên hai image tốt rồi triển khai image lỗi trên **staging** để đo thời gian triển khai và rollback; sau đó gọi `/health` 100 lần qua nginx và 100 lần thẳng vào app để đo độ trễ nginx thêm vào; production không bị ảnh hưởng.

Mỗi cấu hình lặp `so_lan` lần (mặc định 5). Kết quả nằm ở trang Summary của lần chạy và trong Artifacts (`ket-qua-do-build`, `ket-qua-do-trien-khai`).

## Lưu ý về máy ảo trên Windows

Nếu Hyper-V của Windows đang chạy (do Virtualization-based Security, WSL2 hoặc Docker Desktop), VirtualBox phải chạy máy ảo qua Hyper-V (biểu tượng con rùa xanh ở thanh trạng thái) và máy ảo Linux có thể bị treo (`watchdog: BUG: soft lockup`). Khi làm việc với máy ảo, cần tắt Hyper-V (PowerShell quyền Administrator, rồi khởi động lại Windows):

```powershell
manage-bde -protectors -disable C: -RebootCount 1
bcdedit /set hypervisorlaunchtype off
```

Khi cần dùng lại Docker Desktop: thay `off` bằng `auto` rồi khởi động lại.

## Tiến độ

- [x] Tuần 1: môi trường, khung ứng dụng, workflow đầu tiên
- [x] Tuần 2: API CRUD ghi chú, unit test, Dockerfile multi-stage, Docker Compose
- [x] Tuần 3: pipeline CI (lint flake8, coverage, build và push image lên GHCR, cache)
- [x] Tuần 4: triển khai tự động (CD) lên máy ảo VirtualBox qua self-hosted runner, health check sau triển khai
- [x] Tuần 5: rollback tự động khi health check thất bại
- [x] Tuần 6: quét lỗ hổng Trivy, thông báo Discord, ghim action theo commit SHA, vá lỗ hổng image gốc
- [x] Tuần 7: tách staging và production, duyệt thủ công trước khi lên production, nginx làm reverse proxy, ghi số liệu triển khai, workflow đo đạc
