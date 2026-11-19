from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.responses import JSONResponse
from sqlalchemy import text

from app import models  # noqa: F401  (import để SQLAlchemy biết bảng notes)
from app.database import Base, engine
from app.routers import notes


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Tạo bảng nếu chưa có. Các tuần sau có thể thay bằng Alembic migration.
    Base.metadata.create_all(bind=engine)
    yield


app = FastAPI(title="Notes API", version="0.2.0", lifespan=lifespan)
app.include_router(notes.router)


@app.get("/")
def root():
    return {"message": "Notes API is running"}


@app.get("/health")
def health():
    """Kiểm tra ứng dụng và kết nối cơ sở dữ liệu.

    Trả về 200 khi kết nối được PostgreSQL, 503 khi không kết nối được.
    Endpoint này sẽ được pipeline CD dùng để kiểm tra sau khi triển khai.
    """
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return {"status": "ok", "database": "connected"}
    except Exception:
        return JSONResponse(
            status_code=503,
            content={"status": "error", "database": "disconnected"},
        )
