# 상담 기록을 저장하는 기준

## 두 컬렉션의 역할

`counseling_transcripts`는 사용자가 처음 말한 순간부터 같은 세션의 사용자와 챗봇 메시지를 `messages` 배열에 누적한다. 처음 보여 주는 인사말은 제외한다. 메시지 ID, 역할, 본문, 시각과 상담 메타데이터가 들어간다.

`counseling_sessions`는 다음 상담에서 기억을 찾는 데 쓰는 구조화된 기록이다. 현재는 LLM이 전체 대화를 읽고 새 요약문을 만드는 방식이 아니다. 앱이 사용자 발화와 메시지의 상담 메타데이터를 규칙으로 읽어 필드를 채운다. 따라서 사용자의 상황을 완전히 요약한 기록이나 임상 평가로 해석하면 안 된다.

## 언제 저장하는가

원문은 사용자 메시지와 챗봇 응답이 추가될 때 같은 세션 문서를 갱신한다. 요약은 정상 종료 단계에 도달하면 `completed`, 화면을 떠나거나 앱이 중단 상태로 전환되면 `interrupted`로 저장한다. 내용이 없으면 요약을 만들지 않는다. 같은 사용자와 세션 ID로 갱신하므로 요약 문서가 응답마다 늘어나지 않는다. 이미 완료한 요약을 늦게 도착한 중단 요청으로 바꾸지 않는다.

원문과 요약은 별도 요청이다. 요약만 있는 예전 세션이나 요약 없이 원문만 남은 중단 세션이 있을 수 있다. 원문 저장에는 기기 내 재전송 대기열이 있지만, 강제 종료 시 요약 저장까지 보장하지는 않는다.

## 남기는 필드와 근거

| 필드 | 값을 만드는 근거와 용도 |
|---|---|
| `_id` | MongoDB 문서 식별자 |
| `user_id`, `session_id` | 서버가 인증한 사용자와 상담 세션. 같은 사용자의 같은 세션을 찾는다. |
| `week` | 저장 시 앱이 갖고 있는 프로그램 주차. 실제 수행한 기법의 주차나 치료 성과를 뜻하지 않는다. |
| `completion_status` | 앱이 정상 종료 단계에 도달했는지, 도중에 떠났는지 구분한다. 증상 회복 여부가 아니다. |
| `main_concern` | 이번 대화의 첫 구간에서 내용이 있다고 판단한 첫 사용자 발화. 일기 그룹 이름을 대신 넣지 않는다. 핵심 생각과 같으면 생략한다. |
| `core_thought` | 첫 대화 구간에서 첫 성찰 질문, 기법 또는 종료 단계가 시작되기 전의 사용자 발화를 뒤에서부터 확인한다. 걱정하는 생각으로 분류한 문장만 추출하며, 이후의 대안·동의·종료 발화로 바꾸지 않는다. 단순 동의는 제외하고, 근거가 없으면 저장하지 않는다. |
| `alternative_thought` | 4주차 대안적 생각 기법에서 코드가 응답을 인정한 메시지 직전의 사용자 발화. 단순 동의나 챗봇이 제시한 예문을 그대로 사용자 생각으로 저장하지 않는다. |
| `intervention_used` | 세션 메모리에 남은 마지막 기법 ID. 모든 기법의 목록이나 사용자가 실제 연습했다는 증거는 아니다. |
| `intervention_outcome` | 마지막 기법과 연결된 응답 판정. `credited`는 코드가 기법 질문에 맞는 답으로 인정했다는 뜻이고, `acknowledged`는 인정하지 않고 응답을 받았다는 뜻이다. 불안 감소나 치료 효과를 의미하지 않는다. 판정 메시지가 없으면 생략한다. |
| `provenance_ids` | 상담에서 참조한 일기, 과거 상담, 지식 등의 출처 ID. 현재 발화를 가리키는 메시지 ID와 구분한다. |
| `evidence_message_ids` | 해당 값을 만든 현재 세션의 메시지 ID. 아래 기준으로 원문을 찾아 확인한다. |
| `ended_at` | 요약을 저장하는 시각. 중단된 세션에서는 마지막 요약 저장 시각이며, 정확한 마지막 발화 시각은 원문의 `last_message_at`이다. |
| `created_at`, `updated_at` | 서버가 처음 저장한 시각과 마지막 갱신 시각. 데이터 점검과 동시 수정 확인에 쓴다. |
| `memory_terms` | 걱정 주제와 생각에서 만든 검색용 키워드. 사용자가 진술한 별도 사실이 아니다. |

선택 필드는 값이 없으면 DB에 넣지 않는다. `main_concern`과 `core_thought`가 공백과 문장부호를 제외하고 같으면 `core_thought`만 남긴다.

## 근거 메시지를 읽는 방법

`user_id`와 `session_id`가 같은 `counseling_transcripts`에서 `messages.message_id`를 찾는다.

| 키 | 가리키는 메시지 |
|---|---|
| `main_concern`, `core_thought` | 추출한 문장이 있는 사용자 메시지 |
| `alternative_thought` | 대안적 생각으로 저장한 사용자 메시지 |
| `alternative_thought_review` | 해당 답을 인정한 챗봇의 기법 통합 메시지 |
| `intervention_used` | 마지막 기법을 제안한 챗봇 메시지 |
| `intervention_outcome` | 마지막 기법에 대한 응답을 판정한 챗봇 메시지 |

여러 기법을 다룬 세션에서는 대안적 생각의 근거와 마지막 기법의 결과가 다를 수 있다. 예를 들어 4주차 답을 인정한 뒤 7주차 기법으로 넘어가더라도, 4주차 답과 그 판정 메시지의 연결은 유지한다. 과거 대안을 다시 사용할 때는 이 연결 또는 예전 기록의 `credited` 판정을 확인한다.

메시지 ID는 추적을 돕는 참조이며 서버가 발화의 임상적 타당성을 검증했다는 뜻은 아니다. 원문이 없는 과거 기록에는 근거를 만들지 않는다. 기존 문서 정리에서는 사용자 원문에 실제로 포함된 문장에만 ID를 연결하며, 과거에 없던 판정 메시지를 추측해 넣지 않는다.

## 제거한 필드

| 필드 | 제거한 이유 |
|---|---|
| `final_state` | 앱 내부 상태이며 종료 구분은 `completion_status`로 충분하다. |
| `safety_level` | 저장값을 읽는 곳이 없다. 순간적인 코드 판정을 지속적인 위험 평가처럼 남기지 않는다. 실시간 안전 분기는 유지한다. |
| `core_thought_source` | 포괄적인 출처 분류보다 실제 메시지 ID로 확인하도록 바꾼다. |
| `affect` | 단어로 추정한 감정이며 검증된 사용자 진술이 아니다. |
| `sud_start`, `sud_end` | 표준화된 상담 전후 측정값이 아니고 저장값을 읽는 곳도 없다. 대화 속 점수는 원문에 남는다. 별도 일기 점수는 바꾸지 않는다. |
| `activity_recommended` | 추천 문구이며 실행 여부가 아니다. 원문과 중복되고 조회하는 곳이 없다. |
| `unfinished_issue` | 대안이 없으면 핵심 생각을 그대로 복사하던 값이다. 미해결이라고 확인한 근거가 없다. |
| `turn_count`, `started_at` | 원문 컬렉션에 실제 사용자 메시지 수와 첫 발화 시각이 있다. 요약에 별도로 세지 않는다. |

구형 앱이 제거된 필드를 보내도 서버는 보관하지 않는다. 과거 기억을 읽는 코드 일부에는 예전 형식을 위한 호환 처리가 남아 있지만 새 필드를 만들지는 않는다.

## 기존 DB 정리

`backend/scripts/compact_counseling_sessions.py`는 기본적으로 점검만 한다. 환경 파일의 DB 이름과 명시한 이름이 같아야 실행된다.

```sh
PYTHONPATH=backend/app .venv/bin/python backend/scripts/compact_counseling_sessions.py --database mindrim
PYTHONPATH=backend/app .venv/bin/python backend/scripts/compact_counseling_sessions.py --database mindrim --apply
```

`--apply`는 변경 전 전체 요약 문서를 `/tmp`의 권한 `600`인 `.bson.gz` 파일에 백업한 뒤 필드를 정리하고 검색 키워드를 다시 만든다. 정리 도중 앱에서 갱신한 문서는 덮어쓰지 않는다. 원문 컬렉션은 수정하지 않는다. 실행 결과에서 백업 경로와 건너뛴 문서 수를 확인한다.

복구가 필요하면 백업을 gzip으로 풀고 `bson.decode_all`로 문서를 읽어 대상 세션을 확인한다. `_id`를 기준으로 문서를 복원할 수 있지만, 정리 이후 새 대화로 갱신된 기록을 덮어쓰지 않도록 현재 값과 먼저 비교해야 한다. 복구는 자동 실행하지 않는다.

## 관련 코드

- 앱의 값 추출과 근거 연결: `lib/data/counseling/counseling_session_record.dart`, `episode_history.dart`, `user_thought_extractor.dart`
- 저장 시점: `lib/features/counseling/counseling_provider.dart`
- API 스키마: `backend/app/schemas/counseling_session.py`
- 빈 값과 중복 제거: `backend/app/core/counseling_session_storage.py`
- 저장 및 조회: `backend/app/routers/counseling_sessions.py`
