from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, model_validator


class TranscriptMessage(BaseModel):
    message_id: str = Field(min_length=1, max_length=200)
    sequence: int = Field(ge=0)
    role: Literal['user', 'assistant']
    text: str = Field(min_length=1, max_length=50000)
    created_at: datetime


class TranscriptBatch(BaseModel):
    user_id: str = Field(min_length=1, max_length=200)
    week: int = Field(ge=0, le=8)
    messages: list[TranscriptMessage] = Field(min_length=1, max_length=2000)

    @model_validator(mode='after')
    def validate_conversation(self):
        if self.messages[0].role != 'user':
            raise ValueError('첫 사용자 발화부터 저장해야 합니다.')
        if [m.sequence for m in self.messages] != list(range(len(self.messages))):
            raise ValueError('메시지는 0부터 연속된 순서여야 합니다.')
        if len({m.message_id for m in self.messages}) != len(self.messages):
            raise ValueError('메시지 ID가 중복되었습니다.')
        return self


class TranscriptResponse(TranscriptBatch):
    session_id: str
    message_count: int
    turn_count: int
    started_at: datetime
    last_message_at: datetime
    created_at: datetime
    updated_at: datetime


class MemorySearchRequest(BaseModel):
    query: str = Field(min_length=1, max_length=800)
    exclude_session_id: str | None = Field(default=None, max_length=200)
    limit: int = Field(default=5, ge=1, le=10)
