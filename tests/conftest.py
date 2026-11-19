import os

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url

# Test dùng cơ sở dữ liệu RIÊNG (notes_test), không đụng vào dữ liệu thật trong DB notes.
# Phải đặt biến này TRƯỚC khi import app, vì app/database.py đọc DATABASE_URL lúc import.
TEST_DATABASE_URL = os.getenv(
    "TEST_DATABASE_URL",
    "postgresql+psycopg://notes:notes@127.0.0.1:5432/notes_test",
)
os.environ["DATABASE_URL"] = TEST_DATABASE_URL


def _ensure_test_database(url_str: str) -> None:
    """Tạo database kiểm thử nếu chưa có (kết nối qua DB mặc định 'postgres')."""
    url = make_url(url_str)
    admin = create_engine(
        url.set(database="postgres"),
        isolation_level="AUTOCOMMIT",
        connect_args={"connect_timeout": 3},
    )
    with admin.connect() as conn:
        exists = conn.scalar(
            text("SELECT 1 FROM pg_database WHERE datname = :name"),
            {"name": url.database},
        )
        if not exists:
            conn.execute(text(f'CREATE DATABASE "{url.database}"'))
    admin.dispose()


_ensure_test_database(TEST_DATABASE_URL)

from fastapi.testclient import TestClient  # noqa: E402

from app.database import Base, engine  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture(autouse=True)
def clean_tables():
    """Xóa sạch dữ liệu trong DB kiểm thử trước mỗi test để các test độc lập."""
    Base.metadata.create_all(bind=engine)
    with engine.begin() as conn:
        for table in reversed(Base.metadata.sorted_tables):
            conn.execute(table.delete())
    yield


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c
