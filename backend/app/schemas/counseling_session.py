from datetime import datetime
from typing import Annotated, Literal

from pydantic import BaseModel, Field

CompletionStatus = Literal['completed', 'interrupted']
EvidenceField = Literal[
    'main_concern', 'core_thought', 'alternative_thought',
    'alternative_thought_review', 'intervention_used', 'intervention_outcome',
]


class CounselingSessionSummaryBase(BaseModel):
    """기억에 필요한 문장과 코드 판정만 저장한다. 원문은 counseling_transcripts에 있다.

    완료는 대화 종료 상태이지 치료 성공이 아니다. credited는 기법 질문에 맞는
    응답이 확인됐다는 규칙 판정이며 불안 감소나 치료 효과를 의미하지 않는다.
    구형 클라이언트가 보내는 제거된 필드는 기본 extra=ignore로 무시한다.
    """
    week: int = Field(..., ge=0, le=8)
    completion_status: CompletionStatus
    main_concern: str | None = None
    core_thought: str | None = None
    alternative_thought: str | None = None
    intervention_used: str | None = None
    intervention_outcome: Literal['credited', 'acknowledged'] | None = None
    provenance_ids: list[str] = Field(default_factory=list)
    evidence_message_ids: dict[EvidenceField, Annotated[str, Field(min_length=1, max_length=200)]] = Field(default_factory=dict)
    ended_at: datetime


class CounselingSessionUpsert(CounselingSessionSummaryBase):
    session_id: str


class CounselingSessionResponse(CounselingSessionSummaryBase):
    session_id: str
    user_id: str
    created_at: datetime
    updated_at: datetime
