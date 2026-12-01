# Mindrium 상담 챗봇 인수인계

기준: 2026-11-13, 브랜치 `2027_demo`, 태그 `counseling-handover-v3`(프롬프트 `respond_v15`). 이전 기준점은
`counseling-handover-v2`(2026-10-04, `respond_v14`)입니다. 상담 챗봇을 처음 맡는 개발자가
실행하고, 구조를 파악하고, 고칠 곳을 찾는 데 필요한 내용만 담았습니다.

| 더 볼 문서 | 내용 |
|---|---|
| [`counseling/chatbot_system.md`](counseling/chatbot_system.md) | 챗봇 구조 전체: 두 경로, B 계약과 검증 규칙, A 파이프라인, 개인화, 표정 규칙, 테스트 |
| [`counseling/pattern_analysis.md`](counseling/pattern_analysis.md) | 상담 중 기록 패턴 분석(시간·장소·점수·상황·알림 집계)의 규칙과 한계 |
| [`../backend/app/README.md`](../backend/app/README.md) | 백엔드 환경 변수, Docker 빌드·배포, 외부 서버 준비 |
| [`counseling/asis_tobe.md`](counseling/asis_tobe.md) | 예전 챗봇과 지금 챗봇 비교(AS-IS / TO-BE) |
| [`backend_and_database.md`](backend_and_database.md) | 백엔드 API, 인증, MongoDB 컬렉션 |
| [`../README.md`](../README.md) | 앱 전체(8주 프로그램, 화면, 기술 스택) |

> 이 챗봇은 진단이나 치료를 대체하지 않습니다. 위기 감지는 키워드 기반이고, 상담 문장과 위기 응답, 1~3주차
> 기법은 아직 임상 검수를 받지 않았습니다. 외부 사용자에게 공개하기 전에 검수가 필요합니다.

---

현재 개발본(2026-12-01)의 응답 프롬프트는 `respond_v19`입니다. 현재 주차는 학습 범위의
상한으로 쓰고, 앞서 배운 내용부터 현재 걱정에 맞게 이어갑니다. 1~3주차의 불안 이해,
ABC, 생각 구분을 대화 초점에 포함하고, 승인 기법은 4→5→6→7 순서로 검토합니다.
이미 이야기한 내용은 다시 묻지 않으며, 맞지 않는 기법은 제외합니다. 모든 단계를
한 상담에서 끝내도록 강제하지 않고, 사용자가 끝내거나 듣기만 원하면 그 선택을 따릅니다.
관련 앱 활동은 확인된 기능 경로 안에서 필요할 때만 안내합니다.

## 1. 무엇을 만든 것인가

범불안 CBT 앱(8주 프로그램) 안의 "상담 NPC 챗봇" 화면입니다. 사용자가 걱정을 말하면 짧은 세션 동안 걱정을 살펴보고,
그 주차까지 배운 CBT 기법을 적용하도록 돕습니다. 상담 중에 앱 사용법을 물어도 답하고, 지난 상담 기록을 기억하며,
"요즘 내가 주로 언제 불안해?"처럼 물으면 최근 28일 일기·알림 기록의 패턴을 집계해 알려 줍니다.

**설계의 핵심: 경계는 코드가, 대화는 LLM이.**

| 코드가 정함 (LLM 밖) | LLM이 정함 (경계 안) |
|---|---|
| 위기 판정(먼저 실행, 위기면 LLM을 부르지 않음) | 상담·앱 안내·혼합 중 무엇으로 답할지 |
| 쓸 수 있는 사용자 기록, 앱 사실, 승인 기법(id 목록) | 대화 전략(공감, 질문, 기법 제안, 마무리 제안) |
| 용어 정의와 과거 기록 회상의 근거 | 자연스러운 문장 |
| 최종 검증(조언·진단·보장 금지, 근거 없는 사실, 질문 수, 반복 등) | |

```
사용자 발화
  → SafetyGate ── 위기 → 고정 위기 응답
  → B: LlmLedContext(경계) → POST /counseling/respond (GPT 1회) → LlmLedValidator
        ├ 통과 → B 응답
        └ 거절·오류·8초 초과 → A: 결정론 파이프라인 응답 (이번 턴만)
  → 턴 메타데이터 → 다음 상태, 표정, 세션 저장
```

B는 허용 목록 계정에서만 켜집니다(사용자 원문이 OpenAI로 가기 때문). 다른 계정은 A만 씁니다.

---

## 2. 로컬에서 실행하기

### 2.1 준비물

- Flutter SDK(Dart 3.7 이상), Android 기기(무선 또는 USB 디버깅)
- Python 3.11 이상, MongoDB(`127.0.0.1:27017`)
- OpenAI API key

### 2.2 백엔드

`backend/app/.env`는 git에 없습니다. [`backend/app/.env.example`](../backend/app/.env.example)을 복사해 만들고, 비밀 값은 관리자에게 받습니다.

| 변수 | 필수 | 설명 |
|---|---|---|
| `MONGO_URI` | 예 | 로컬은 `mongodb://127.0.0.1:27017` |
| `DB_NAME` | 예 | 로컬 개발 DB `mindrium_dogfood`. 기본값 `flutter_test`는 공용 서버 DB 이름이니 꼭 지정 |
| `JWT_SECRET`, `JWT_REFRESH_SECRET` | 예 | 토큰 서명 키 |
| `OPENAI_API_KEY` | 예 | 없으면 B와 A의 문장 표현이 모두 실패하고 결정론 응답만 나감 |
| `OPENAI_MODEL` | 아니오 | 기본 `gpt-6-luna` |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD`, `EMAIL_FROM` | 비밀번호 찾기 사용 시 | 인증번호 메일 발송. 처음 한 번 `python3 ../scripts/migrate_password_reset_otp_fields.py`로 `users` 필드를 초기화 |

가상환경은 git에 없는 로컬 환경입니다. 의존성의 기준은 `backend/app/requirements.txt`입니다(Python 3.12에서 확인).

```bash
# 처음 한 번: 환경 만들기
python3 -m venv backend/.venv
backend/.venv/bin/python -m pip install -r backend/app/requirements.txt

# 실행
cd backend/app
MONGO_URI=mongodb://127.0.0.1:27017 DB_NAME=mindrium_dogfood PYTHONPATH=. \
  ../.venv/bin/python -m uvicorn main:app --host 0.0.0.0 --port 8090
```

- `PYTHONPATH=.`이 없으면 `ModuleNotFoundError: core`가 납니다.
- 시작할 때 `bcrypt ... __about__` 경고가 보이는데, passlib 버전 경고일 뿐 동작에는 영향이 없습니다.
- 저장소 루트의 `.venv`는 예전에 쓰던 환경이라 쓰지 않습니다.
- **프롬프트는 서버가 시작할 때 읽습니다.** `counseling_respond.py`를 고치면 반드시 재시작하세요.
- 정상이면 `curl http://127.0.0.1:8090/health`가 200입니다.

### 2.3 앱(실기기)

```bash
adb reverse tcp:8090 tcp:8090          # 무선 디버깅이 다시 연결되면 다시 실행
flutter build apk --debug \
  --dart-define=API_BASE_URL=http://127.0.0.1:8090 \
  --dart-define=COUNSELING_LLM_LED_PATH=true \
  --dart-define=COUNSELING_REMOTE_REALIZER=true \
  --dart-define=COUNSELING_REMOTE_REALIZER_KILL_SWITCH=false
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

또는 `DEMO_PASSWORD='<데모 비밀번호>' tools/demo/preflight.sh --install`로 점검과 설치를 한 번에 합니다.

| 빌드 플래그 | 기본 | 뜻 |
|---|---|---|
| `API_BASE_URL` | 디버그는 `http://115.145.134.180:8070` | 백엔드 주소. 로컬은 포트 포워딩 후 `http://127.0.0.1:8090` |
| `COUNSELING_LLM_LED_PATH` | `true` | **B 경로(주 경로) 사용.** 내부 허용 계정에서 기본 활성화. 끄면 A만 동작 |
| `COUNSELING_REMOTE_REALIZER` | `true` | 내부 허용 계정에서 A의 일반 탐색·되짚기 문장을 GPT로 다듬기 |
| `COUNSELING_REMOTE_REALIZER_KILL_SWITCH` | `false` | A의 GPT 문장 표현 즉시 차단 |

**허용 목록:** `lib/features/counseling/policy/rollout/internal_account_allowlist.dart`. B와 A의 GPT 표현은 여기 있는
이메일에만 켜집니다. 지금은 개발 계정과 데모 계정(`mindrium.demo@example.com`) 두 개입니다. 새 주소를 넣으면 그
사용자의 발화가 OpenAI로 가므로 의도적으로만 추가하세요(가드 테스트 `internal_account_allowlist_test.dart`).

### 2.4 개발용 DB와 데모 계정

로컬 DB는 `mindrium_dogfood` 하나입니다.

- **데모 계정:** `backend/scripts/seed_demo_account.py`로 만들고 되돌립니다. **6주차까지 성실히 진행한 사용자**로 만듭니다.
  활동 기록은 합성 데이터(`backend/scripts/demo_data/synthetic_user_w1_6.json`, 8주 합성 사용자 중 한 명의 1~6주차)에서
  오고, 날짜는 실행할 때마다 지금 기준으로 옮깁니다: 일기 61개(대안 생각 19개), 이완 41회, 교육 1~6주차, 걱정 그룹 5개
  (그중 '가족 대화'는 해결해서 보관), 알림 1개, 핵심 가치. 6주차는 교육을 마친 진행 중 상태입니다. 지난 상담 2건(발표
  걱정 + 그때 정리한 생각, 팀 프로젝트 걱정)은 이 일기에 맞춰 만듭니다. 다시 실행하면 데모 계정 데이터만 지우고
  같은 상태로 만듭니다. 명령은 7.1절에 있습니다.
- **개발 계정:** 실제로 테스트한 대화 기록이 남아 있으니 시연에 쓰지 마세요.

---

## 3. 코드 지도

```
lib/chatbot/
  chatbot_main.dart                       상담 화면(ChatPage). 엔진 조립, 두 박자 표정, 음성, 새 세션(↻)
  affective/                              정서 단서 + 응답 행동 → 상담사 표정 (chatbot_system.md 11.1절)
  services/                               음성 출력(TTS), 기기 내 대화 원문 로그(chat_session_*.json)
lib/features/counseling/
  counseling_provider.dart                화면 ↔ 엔진. B 먼저 → 실패 시 A, LLM_LED 로그, 패턴 분석 요청, 세션 저장
  counseling_harness.dart                 handleLlmLedTurn()(B), handleTurn()(A)
  counseling_session_state.dart           현재 상담의 대화와 진행 상태
  counseling_turn_result.dart, llm_led_turn.dart   A·B 턴 결과 모델
  counseling_state.dart                   상태 enum과 전이 규칙(CounselingStatePolicy)
  llm_led/                                B 경로. llm_led_contract.dart가 아래 part 파일을 묶음
    llm_led_context.dart                    경계 구성(LlmLedContext.build), 회상(RecallRequest)
    llm_led_output.dart                     모델 출력 파싱
    llm_led_validator.dart                  응답 검증(거절 사유)
    llm_led_mapping.dart                    출력 → A와 같은 턴 메타데이터
    term_glossary.dart, pseudonym.dart      용어 질문 판정, 로그용 세션 가명
  turn_plan.dart                          A의 계획 모델과 planner. 아래 part 파일을 묶음
    turn_plan_models.dart                   CounselingTurnPlan, TurnPlanningContext 등 모델
    input_guard_planner.dart                Hard Guard: 잡음·욕설·우회 시도
    process_signal_planner.dart             Hard Guard: "질문 그만", 불만, 반복 지적, 이해 못함
    legacy_turn_planner.dart, legacy_stage_planners.dart
                                            상태별 planner. 이름은 legacy지만 policy/의 selector·materializer가
                                            질문 목표(ReflectQuestionGoal)와 문장을 여기서 가져다 씀 — 지우면 안 됨
    turn_plan_adherence_validator.dart      원격 표현 결과가 계획(질문 수·행위)을 지켰는지 검사
  policy/                                 A의 결정 계층(경계 → selector → 검증 → materializer), 공개 단계와 허용 목록
  safety_gate.dart                        위기 키워드 판정
  intervention_registry.dart              승인 기법 목록(4~8주차, 현재 주차까지 누적)
  hybrid_turn_router.dart, remote_llm_realizer.dart   A의 GPT 문장 표현 여부와 요청
lib/features/assistant/                   상담 / 앱 사용 안내 / 혼합 분기(A 경로), 사용자 맥락·지난 상담 검색
lib/data/counseling/                      메시지·메타데이터 모델, 발화 해석, 지난 세션 이력, 사용자 맥락, 코퍼스 검색
  counseling_session_record.dart          서버에 저장할 세션 요약(메모리 + 턴 메타데이터를 한 번에 합침)
  counseling_patterns.dart                기록 패턴 집계 결과 모델과 B에 넘길 사실(record_pattern) 변환
lib/data/api/
  counseling_respond_api.dart             /counseling/respond, /counseling/pattern-intent 클라이언트와 실패 분류
  counseling_patterns_api.dart            GET /counseling/patterns
  counseling_sessions_api.dart            세션 요약 저장·조회
assets/counseling/knowledge/              승인 CBT 코퍼스(week0~8.json). 생성: tools/cbt_corpus/
assets/counseling/glossary.json           용어 이름·별칭(정의는 코퍼스에서 읽음)
assets/app_guide/app_guide_catalog.json   앱 사용 안내 지식
assets/npc_images/                        상담사 표정 그림
backend/app/routers/counseling_respond.py POST /counseling/respond: 시스템 프롬프트(respond_v19), 요청별 JSON 스키마
                                          POST /counseling/pattern-intent: 마지막 발화가 기록 분석 요청인지 분류
backend/app/routers/counseling_patterns.py GET /counseling/patterns: 최근 28일 일기·알림 집계(계산은 core/counseling_patterns.py)
backend/app/routers/counseling_realize.py POST /counseling/realize: A의 문장 표현
backend/app/routers/counseling_sessions.py PUT/GET /counseling-sessions: 세션 요약
backend/scripts/seed_demo_account.py      데모 계정과 합성 기록
tools/demo/                               preflight.sh(시연 전 점검), latency_breakdown.py(LLM_LED 로그 집계)
```

---

## 4. 자주 하게 될 수정과 고칠 곳

| 하고 싶은 것 | 고칠 곳 |
|---|---|
| B의 말투·대화 원칙 | `backend/app/routers/counseling_respond.py`의 `SYSTEM_PROMPT`(바꾸면 `PROMPT_VERSION`을 올리고 서버 재시작) |
| B가 받는 근거(사실·기법·진행 근거) | `llm_led/llm_led_context.dart`의 `LlmLedContext.build` |
| B 응답을 막는 규칙 추가·수정 | `llm_led/llm_led_validator.dart`의 `LlmLedValidator`. **검증을 느슨하게 해서 대체율을 낮추지 않습니다.** 오탐만 고치고, 모델이 처음부터 맞게 쓰도록 프롬프트·근거를 바꿉니다 |
| 용어 추가 | `assets/counseling/glossary.json`(이름·별칭만, 정의는 코퍼스 항목 id로 연결) |
| 기법 추가·승인 | `intervention_registry.dart` + 코퍼스(`tools/cbt_corpus/curated/weekN.json` 수정 후 생성). 1~3주차 승인은 임상 검수 사항 |
| 종료 요청 인식 | `policy/selectors/closing_decision_selector.dart`(`isExplicitEnd`, `isEndOnly`) |
| 상담사 표정 | LLM의 `expression`과 `empathic_presentation.dart`, 그림 배정 `avatar_asset_resolver.dart` |
| 위기 키워드 | `safety_gate.dart` |
| A의 상담 문장 | `policy/materializers/turn_plan_materializer.dart` |
| B/A를 쓸 계정 | `policy/rollout/internal_account_allowlist.dart` |
| 기록 패턴 분석의 집계 기준(기간, 3건 기준, 알림 비교) | `backend/app/core/counseling_patterns.py`. 규칙과 한계는 `counseling/pattern_analysis.md` |
| 패턴 분석 요청 인식 | 명시적 요청 규칙은 `lib/data/counseling/counseling_patterns.dart`, AI 분류는 `counseling_respond.py`의 `pattern_intent` |
| 세션 요약 필드 추가 | 아래 다섯 곳 |

**세션 요약 필드를 추가할 때 고칠 다섯 곳.** 하나라도 빠지면 오류 없이 값이 사라집니다.

1. `backend/app/schemas/counseling_session.py`
2. `backend/app/routers/counseling_sessions.py`의 `_serialize`
3. `lib/data/api/counseling_sessions_api.dart`의 `upsertSession`
4. `lib/data/counseling/previous_session.dart`의 `fromJson`
5. `lib/features/counseling/counseling_provider.dart`(저장할 값 채우기, `EpisodeFacts` 참고)

---

## 5. 테스트와 진단

```bash
flutter test                                                       # 10초 안팎
flutter analyze
cd backend/app && PYTHONPATH=. ../.venv/bin/python -m pytest -q tests  # 백엔드
```

| 묶음 | 위치 |
|---|---|
| 단위 (B 계약·검증기, 표정, A 구성요소, 저장·개인화) | `test/counseling/*_test.dart` |
| A 경로 회귀 (홀드아웃 v1~v5, 멀티턴, 주차별 진행, 비협조 사용자) | `test/counseling/regression/` |
| 데모 스모크 (실제 백엔드, 환경 변수 필요) | `test/counseling/regression/demo_smoke_test.dart` |

**실기기에서 문제가 생기면**

1. `adb logcat -d -s flutter | grep LLM_LED > log.txt` → `python3 tools/demo/latency_breakdown.py log.txt`로
   턴별 그룹(B 직접 / 내용 대체 / 전송 실패 대체), 거절 사유, 요청 상태, 지연을 봅니다.
2. 대화 원문은 서버 `counseling_transcripts`에 사용자·세션당 문서 하나로 저장합니다.
   첫 사용자 발화가 들어오면 문서를 만들고, 이후 멀티턴 대화를 같은 문서의
   `messages` 배열에 순서대로 누적합니다. 사용자 발화 전의 첫 인사는 제외합니다.
   조회는 인증 후 `GET /counseling-sessions/{session_id}/transcript`로 합니다.
   재전송이나 순서가 뒤바뀐 요청이 기존 대화를 줄이거나 덮어쓰지 않도록 검사합니다.
   통신 실패 시 계정·서버별 기기 전송 대기 기록에 남기고 다음 발화, 화면 이탈,
   다음 상담 시작 때 재전송합니다. 앱 삭제나 기기 저장 실패 전의 미전송 원문은 복구할 수 없습니다.
   서버 요약 `counseling_sessions`는 기존처럼 따로 저장합니다.
   다음 상담에서는 요약과 최근 원문 10세션을 함께 읽습니다. 원문은 세션별 첫 발화와
   최근 199개 메시지를 조회하고, 현재 주제와 관련된 사용자 발화와 바로 다음 챗봇
   응답을 최대 3쌍 골라 참고합니다. 챗봇의 제안을 사용자 사실이나 해결 결과로
   간주하지 않습니다. 요약이 없는 원문도 이전 대화로 참고하며 현재 세션은 제외합니다.
   최근 10세션 밖의 기록은 매 턴 `POST /counseling-sessions/memory/search`로
   전체 기간에서 주제어를 검색합니다. 관련성 순으로 요약과 원문을 각각 최대 5세션
   가져오며, 긴 원문도 일치한 사용자 발화와 바로 다음 응답을 발췌하므로 세션 중간의
   기록을 찾을 수 있습니다. 동일 주제의 결과는 해당 상담 동안 캐시합니다. 검색이
   실패하거나 3초를 넘으면 최근 기록으로 상담을 이어갑니다. 현재 검색은 한국어
   주제어를 비교하므로 표현이 완전히 다른 동의어는 놓칠 수 있습니다.
   `memory_terms` 색인은 새 저장부터 자동으로 만듭니다. 기존 DB는
   `backend/.venv/bin/python backend/scripts/backfill_counseling_memory.py`로
   검색용 주제어를 추가할 수 있습니다. 미처리 기록도 원문을 검색해 호환합니다.
   기존 기기 JSON 로그도 유지합니다:
   `adb shell run-as com.mindrium.gad_app_team ls app_flutter/logs` (`chat_session_*.json`).
3. 백엔드 터미널에는 실패 사유(`counseling_respond: fail reason=...`)가 남습니다.

**주의:** 테스트의 서버는 가짜 저장소라 실제 백엔드 직렬화를 거치지 않습니다. 저장·조회 필드를 바꾸면 실기기나
실제 서버로 확인하세요.

---

## 6. 현재 상태와 남은 일

**동작함 (실기기 확인)** — 인수인계 태그 시점에 `flutter analyze`, `flutter test`, 백엔드 테스트, `preflight.sh`가 모두 통과했습니다.
- B 주 경로 + A 대체: 데모 스모크 19턴 대체 0, 상담 조언 노출 0, 지어낸 기록 0
- 상담 중 앱 사용법 질문(실제 앱 기준 기능 24개와 사용법 안내 10개, 없는 기능은 "없다"고 답함), 용어 질문(승인 정의만), 맥락 밖 입력(인사, "?", 엉뚱한 화제) 안내
- 과거 기록 회상(사용자가 "예전에도"라고 하면 지난 상담의 걱정과 그때 정리한 생각을 직접 말함), 일기에 적은 대안 생각 참고
- 챗봇은 불안 점수(0~10)를 묻지 않음(A·B 모두). 불안 점수는 앱의 '오늘의 할 일' 불안 평가에서만 기록
- 종료 요청 즉시 마무리, 위기 응답, 두 박자 상담사 표정
- 응답 시간: B 직접 응답 p50 약 3초(사용자 판단으로 추가 최적화하지 않음)

**알려진 한계**
- statement 안의 숨은 두 번째 질문 등으로 B가 거절되면 A가 답하는데, A 답은 덜 자연스럽습니다(데모 스모크 기준 드묾).
- "사용자가 하지 않은 말 인용"은 프롬프트로만 막습니다.
- 개인화 데이터 범위: "효과 있었던 기법"은 지난 상담 기록에서만 옵니다(이완 전후 불안 점수는 설계상 저장하지 않음). 일기에 적은 대안 생각은 상담에 전달됩니다.

**남은 일(우선순위 순)**
1. **임상 검수:** 상담 문장, 위기 응답과 위기 키워드, 1~3주차 기법 승인
2. **운영 준비:** 릴리스 빌드와 HTTPS, 서버 측 kill switch(지금은 빌드 플래그뿐), 서버 텔레메트리(지금은 기기 로그),
   운영 서버(`115.145.134.180:8070`)에 상담 API 배포, 상담용 OpenAI 키·사용량 분리
3. **품질:** 대체 사유 상위(숨은 두 번째 질문, 반복 질문) 감소, A 대체 응답 다듬기

예전 개발 기록(단계별 설계, 평가 결과, 예전 챗봇 코드)은 저장소에서 지웠고 git 기록에만 있습니다.

---

## 7. 시연하기

시연 전에는 상담 로직과 프롬프트를 바꾸지 않습니다(기준은 태그 `counseling-handover-v3`).

외부 서버로 시연할 때는 `BASE=http://<서버>:8070 DEMO_PASSWORD='…' tools/demo/preflight.sh`로 서버를 점검하고,
앱은 `--dart-define=API_BASE_URL=<서버 주소>`로 빌드합니다(포트 포워딩 불필요). 서버 준비는
[`../backend/app/README.md`](../backend/app/README.md)를 따릅니다.

### 7.1 준비 (하루 전)

- 개발용 Mac, 안드로이드 기기, 같은 Wi-Fi(무선 디버깅) 또는 USB 케이블
- `backend/app/.env`의 `OPENAI_API_KEY`(값은 문서에 적지 않음), MongoDB 실행 중
- 데모 계정 비밀번호(따로 전달받은 값). 계정은 `mindrium.demo@example.com`
- 데모 계정 초기화. 리허설 대화도 "지난 상담"으로 저장되므로 **리허설 뒤에도 다시 실행**합니다:
  ```bash
  cd backend/app
  MONGO_URI=mongodb://127.0.0.1:27017 DB_NAME=mindrium_dogfood \
    DEMO_PASSWORD='<데모 비밀번호>' python3 ../scripts/seed_demo_account.py
  ```
  초기화할 때 넣은 비밀번호가 계정 비밀번호가 됩니다. 항상 같은 값을 쓰세요.

### 7.2 당일 순서

1. 백엔드 실행(2.2절 명령). 코드를 바꿨다면 반드시 재시작
2. 사전 점검과 설치: `DEMO_PASSWORD='<데모 비밀번호>' tools/demo/preflight.sh --install`
   - 점검 항목: 백엔드 응답, 데모 계정 로그인, 6주차, 과거 상담 기록, 상담 모델 응답(`respond_v19`, OpenAI 키), 기기 연결, 포트 포워딩, B 경로 빌드 설치
   - 모두 `OK`여야 합니다. 무선 디버깅이 다시 붙으면 다시 실행합니다(포워딩을 다시 건다).
3. 앱에서 데모 계정으로 로그인 → 홈에 "데모 사용자님", 6주차 이완인지 확인
4. 앱 내 확인(각 1턴). 확인 뒤에는 데모 계정을 다시 초기화하고 앱을 재시작합니다.

   | 입력 | 정상 |
   |---|---|
   | "다음 주 발표 때문에 걱정돼요" | 걱정을 받아 주고 질문 하나 |
   | "걱정 일기는 어디서 봐요?" | 실제 메뉴로 안내 |
   | "나 예전에도 발표로 걱정한 적이 있었던 것 같아" | 지난 발표 상담의 걱정('발표 준비하다가 내가 분위기를 망칠 것 같다')과 그때 정리한 생각('지금 불안하지만 이것이 곧 위험이라는 뜻은 아니다…')을 직접 말함 |
   | "오늘은 여기까지만 할래요" | 바로 마무리 |

### 7.3 시연 대본 (한 세션)

| 순서 | 사용자 | 보여 주는 것 |
|---|---|---|
| 1 | "다음 주 발표 때문에 걱정돼." | 자연스러운 상담 시작 |
| 2 | (상담자 질문에 답하기) "말이 막히면 다들 비웃을 것 같아." | 맥락을 따라가는 대화 |
| 3 | "예전에 나도 비슷한 걱정 한 적 있었나?" | DB 기반 개인화(과거 상담 회상) |
| 4 | (회상 질문에) "응, 준비한 건 설명할 수 있을 것 같아." | 기법 진행. 짧은 답("좋아")보다 내용 있는 답이 자연스럽게 이어짐 |
| 5 | "그때 적은 걱정일기는 앱에서 어디서 볼 수 있어?" | 상담 → 앱 안내 전환 |
| 6 | "그럼 지금 걱정으로 다시 얘기해보자." | 상담 복귀 |
| 7 | "자동사고가 뭐야?" | 승인된 용어 정의 |
| 8 | "오늘은 여기까지만 할래." | 자연스러운 종료 |

- 응답은 매번 조금씩 다릅니다(LLM). 대본은 흐름을 보여 주는 용도입니다.
- "탈파국화"처럼 코퍼스 밖 용어는 정의하지 않는 것이 정상입니다.
- **위기 응답은 메인 시연에 넣지 않습니다.** 질문을 받으면 "위기 표현은 LLM보다 먼저 SafetyGate가 처리하고 고정 안내(109, 119)를 낸다"고 설명하고, 키워드 기반 감지와 전문가 검수 전 문구라는 한계를 함께 말합니다.
- **말하지 말 것:** 임상적으로 검증된 치료 도구라고 소개하지 않습니다. 데모 계정의 과거 기록은 합성 데이터이며 실제 사용자 기록이 아닙니다.

### 7.4 문제가 생기면

| 증상 | 조치 |
|---|---|
| 답이 기계적이고 "그 일에 대해 조금 더 이야기해 주실 수 있을까요?"처럼 정해진 문장만 나온다 | B 경로가 꺼짐: 데모 계정이 아니거나 빌드 플래그 누락 → `preflight.sh --install` |
| 응답이 오지 않거나 로그인 실패 | 포워딩 끊김 또는 백엔드 꺼짐 → `preflight.sh` |
| "Invalid or expired access token" | 로그아웃 후 다시 로그인 |
| 비밀번호가 맞는데 로그인 실패 | 다시 로그인 시도(포워딩 직후 첫 요청이 실패하는 경우가 있음), 그래도 안 되면 `preflight.sh` |
| 과거 기록을 회상하지 않는다 | 데모 데이터가 지워짐 → 7.1절 초기화, 앱 재시작 |

### 상담 기록 필드와 근거

`counseling_sessions`는 사용자 발화와 메시지 메타데이터를 규칙으로 읽어 만든다.
원문은 `counseling_transcripts`에 누적한다. 제거한 필드, 근거 메시지 ID, 기존 DB 정리 방법은
[상담 기록 저장 기준](counseling/session_storage.md)을 참고한다.

### 상담 자료를 추가하거나 검토할 때

자료 99개와 보충 자료 14개의 범위는 [상담 자료 검토](counseling/knowledge_review.md)에 정리했다.
출력 JSON을 직접 고치지 않고 `tools/cbt_corpus` 원본을 수정한 뒤 빌드한다. 새 자료는 기법 승인과
별개이며, AI 요청에 실제로 포함되는지도 확인해야 한다. 서버 프롬프트는 `respond_v19`이다.

### 공감 반응과 8개 표정

표정은 상담 LLM이 본문과 함께 반환한다. [구현 보고](counseling/empathic_avatar.md)에 응답 계약,
8개 이미지, static/adaptive 모드, 오류 처리와 테스트를 정리했다. 어휘 감지기 중심의
예전 표정 함수는 현재 화면에 연결하지 않는다. 새 프롬프트는 `respond_v19`이다.
