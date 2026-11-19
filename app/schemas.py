from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field


class NoteIn(BaseModel):
    """Dữ liệu client gửi lên khi tạo (POST) hoặc sửa (PUT) ghi chú."""

    title: str = Field(min_length=1, max_length=200)
    content: str = ""


class NoteOut(BaseModel):
    """Dữ liệu API trả về."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    title: str
    content: str
    created_at: datetime
    updated_at: datetime
