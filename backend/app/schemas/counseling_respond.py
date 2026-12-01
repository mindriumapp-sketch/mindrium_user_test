# Phase 14.X: Bounded LLM-led 응답 계약. docs/counseling/phase14x_bounded_llm_led.md.
# 코드가 넘긴 사실·기법·앱 사실 id 안에서만 고른다. id 검증은 앱(Dart) 검증기가 한다.
from typing import List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, model_validator, field_validator

Domain = Literal["counseling", "app_guide", "mixed"]
Move = Literal[
    "acknowledge", "restate", "reflect_emotion", "clarify", "open_question",
    "ask_evidence", "ask_alternative", "ask_probability", "connect_past_record",
    "summarize", "listen", "repair", "intervention_question", "integrate",
    "answer_app", "offer_close", "finalize",
]
InterventionStep = Literal["prompt", "integration"]
SessionAction = Literal["continue", "offer_close", "finalize"]

DOMAINS = Domain.__args__
MOVES = Move.__args__
SESSION_ACTIONS = SessionAction.__args__


class Turn(BaseModel):
    model_config = ConfigDict(extra="forbid")
    role: Literal["user", "assistant"]
    text: str = Field(..., max_length=1200)


class Fact(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: str = Field(..., max_length=120)
    kind: str = Field(..., max_length=40)
    text: str = Field(..., max_length=900)


class Technique(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: str = Field(..., max_length=120)
    name: str = Field(..., max_length=120)
    week: int
    purpose: str = Field(..., max_length=600)
    question_guide: str = Field("", max_length=600)


class LearningStep(BaseModel):
    model_config = ConfigDict(extra="forbid")
    week: int = Field(ge=1, le=7)
    focus: str = Field(max_length=120)
    source_id: str = Field(max_length=120)
    app_fact_id: str = Field(max_length=120)
    guidance: str = Field(max_length=600)
    covered: bool


class CounselingGuidance(BaseModel):
    """읽기 전용 보충 자료. 사용자 사실이나 기법 허용 목록이 아니다."""
    model_config = ConfigDict(extra="forbid")
    id: str = Field(min_length=1, max_length=120)
    week: int = Field(ge=0, le=8)
    title: str = Field(max_length=120)
    guidance: str = Field(max_length=900)


class Progress(BaseModel):
    """참고용 진행 상황. 응답을 강제하지 않는다."""

    model_config = ConfigDict(extra="forbid")
    stage: str = Field(..., max_length=20)
    counseling_guidance: List[CounselingGuidance] = Field(default_factory=list, max_length=4)
    learning_path: List[LearningStep] = Field(default_factory=list, max_length=7)
    next_learning_week: Optional[int] = Field(None, ge=1, le=7)
    recommended_intervention: Optional[str] = Field(None, max_length=120)
    round_worry: Optional[str] = Field(None, max_length=400)
    asked_goals: List[str] = Field(default_factory=list)
    intervention_pending: Optional[str] = Field(None, max_length=120)
    intervention_used: List[str] = Field(default_factory=list)
    closing_proposed: bool = False
    continuation_used: bool = False
    # respond_v2: structured progress evidence (advisory, not a script)
    concern_identified: bool = False
    thought_identified: bool = False
    evidence_explored: bool = False
    alternative_explored: bool = False
    intervention_available: bool = False
    intervention_completed: bool = False
    recent_no_progress_turns: int = 0
    exchange_count: int = 0
    recent_questions: List[str] = Field(default_factory=list, max_length=3)
    # respond_v3: exploration has run its course for this worry
    explore_closed: bool = False
    exploratory_questions: int = 0
    retry_feedback: Optional[Literal['repeated_question', 'repeated_reply']] = None


class TermRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    status: Literal["approved", "unknown"]
    term_id: Optional[str] = Field(None, max_length=60)
    name: str = Field(..., max_length=60)
    definition: Optional[str] = Field(None, max_length=1200)


class RecallRequest(BaseModel):
    """respond_v11: 사용자가 과거를 언급했을 때 코드가 고른 지난 에피소드."""

    model_config = ConfigDict(extra="forbid")
    fact_id: str = Field(..., max_length=120)
    worry: str = Field(..., max_length=600)
    alternative: Optional[str] = Field(None, max_length=600)


class CounselingRespondRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    request_id: str = Field(..., min_length=1, max_length=64)
    current_week: int = Field(..., ge=0, le=8)
    conversation: List[Turn] = Field(..., min_length=1, max_length=12)
    progress: Progress
    user_facts: List[Fact] = Field(default_factory=list, max_length=20)
    techniques: List[Technique] = Field(default_factory=list, max_length=10)
    app_facts: List[Fact] = Field(default_factory=list, max_length=60)
    # respond_v4: the term this message asks about, resolved by the app.
    term_request: Optional["TermRequest"] = None
    # respond_v11: the past episode to recall, resolved by the app.
    recall: Optional[RecallRequest] = None


    @model_validator(mode="after")
    def guidance_stays_within_learned_weeks(self):
        if any(item.week > self.current_week for item in self.progress.counseling_guidance):
            raise ValueError("배우지 않은 주차의 보충 자료입니다.")
        return self


class InterventionChoice(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    id: str
    step: InterventionStep


Expression = Literal['neutral', 'careful', 'reassure', 'sad', 'surprised', 'thinking', 'warm_smile', 'profile']
UserEmotion = Literal['unknown', 'neutral', 'anxiety', 'sadness', 'loneliness', 'shame', 'anger', 'overwhelmed', 'relief', 'joy', 'mixed']
EmotionIntensity = Literal['unknown', 'low', 'moderate', 'high']
ResponseIntent = Literal['greet', 'listen', 'empathize', 'comfort', 'clarify', 'explore', 'inform', 'encourage', 'celebrate', 'positive_surprise', 'repair', 'close', 'safety']


class AgentOutput(BaseModel):
    """모델 출력의 유일하게 허용되는 형태 (respond_v2).

    문장(statement)과 질문(question)을 나눠 질문은 최대 1개만 가능하다. 기법은 하나의
    객체(id와 단계)라서 id 없는 기법 단계는 만들 수 없다.
    """

    model_config = ConfigDict(extra="forbid", strict=True)
    # 표시용 추정이며 진단이나 보관할 사용자 사실이 아니다.
    user_emotion: UserEmotion = 'unknown'
    emotion_intensity: EmotionIntensity = 'unknown'
    response_intent: ResponseIntent = 'listen'
    expression: Expression = 'neutral'

    @field_validator('expression', 'user_emotion', 'emotion_intensity', 'response_intent', mode='before')
    @classmethod
    def normalize_presentation(cls, value, info):
        allowed, fallback = {
            'expression': (Expression.__args__, 'neutral'),
            'user_emotion': (UserEmotion.__args__, 'unknown'),
            'emotion_intensity': (EmotionIntensity.__args__, 'unknown'),
            'response_intent': (ResponseIntent.__args__, 'listen'),
        }[info.field_name]
        return value if isinstance(value, str) and value in allowed else fallback

    @model_validator(mode='after')
    def avoid_incongruent_expression(self):
        negative = self.user_emotion in {'anxiety', 'sadness', 'loneliness', 'shame', 'anger', 'overwhelmed'}
        severe = self.emotion_intensity == 'high' and self.user_emotion != 'joy'
        # 감정을 받아 주거나 빠진 내용을 확인하는 질문은 숙고 자체가 아니다.
        if self.expression == 'thinking' and self.response_intent != 'explore':
            if self.response_intent == 'comfort':
                self.expression = 'reassure'
            elif self.response_intent in {'empathize', 'clarify'} and negative:
                self.expression = 'sad' if self.user_emotion in {'sadness', 'loneliness'} else 'careful'
            else:
                self.expression = 'neutral'
        if (negative or severe) and (self.expression in {'profile', 'surprised'} or
                                      (severe and self.expression == 'warm_smile')):
            self.expression = 'sad' if self.user_emotion in {'sadness', 'loneliness'} else 'careful'
        elif self.expression == 'surprised' and (self.user_emotion != 'joy' or self.response_intent != 'positive_surprise'):
            self.expression = 'neutral'
        elif self.expression == 'profile' and self.response_intent not in {'greet', 'celebrate'}:
            self.expression = 'neutral'
        return self

    domain: Domain
    dialogue_moves: List[Move] = Field(..., min_length=1, max_length=5)
    intervention: Optional[InterventionChoice]
    used_user_fact_ids: List[str]
    used_app_fact_ids: List[str]
    definition_id: Optional[str]
    session_action: SessionAction
    statement: str = Field(..., min_length=1, max_length=500)
    question: Optional[str] = Field(None, max_length=200)


class CounselingRespondResponse(BaseModel):
    request_id: str
    output: AgentOutput
    model: str
    prompt_version: str
    latency_ms: int
    prompt_tokens: int = 0
    completion_tokens: int = 0
