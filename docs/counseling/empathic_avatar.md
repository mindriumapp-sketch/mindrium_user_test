# 공감 반응에 따라 바뀌는 상담사 표정

구현일: 2026-12-01. 서버 프롬프트: `respond_v19`.

## 동작 방식

기존 상담 답변을 만드는 한 번의 LLM 호출에서 감정 단서, 응답 의도, 표정을 함께 반환한다. 별도의 감정 분류 모델이나 표정 선택 API를 호출하지 않는다. 기존에 있던 일기 분석 의도 분류 등 다른 기능의 호출 수는 이 기능과 별개다.

모델에는 현재 발화와 최대 12개 메시지의 대화 맥락, 기존 상담 정책·기법·사실 범위를 그대로 전달한다. 실제 답변을 먼저 구성하고 그 답변의 역할에 맞는 표정을 고르도록 했다. 부정적인 감정이라고 모두 같은 얼굴로 분류하지 않고, 인정·위로·탐색을 구분한다. 같은 감정에도 답변 의도에 따라 다른 표정을 쓸 수 있고, 같은 상황이면 같은 표정을 유지할 수 있다.

기존의 `statement`와 `question`을 유지한다. 사용자 화면의 답변은 두 필드를 합친 내용이며 별도의 `reply` 필드를 중복으로 만들지 않았다. 기법·사용자 기록·앱 기능·종료 상태를 검사하는 기존 검증을 통과한 답변만 화면에 반영한다.

## 구조화된 응답

`output`의 예시는 다음과 같다. 표시용 정보는 상담 정책을 바꾸는 근거가 아니다.

```json
{
  "domain": "counseling",
  "dialogue_moves": ["acknowledge", "listen"],
  "intervention": null,
  "used_user_fact_ids": [],
  "used_app_fact_ids": [],
  "definition_id": null,
  "session_action": "continue",
  "statement": "그 마음을 혼자 감당하기 버거우셨겠어요.",
  "question": null,
  "user_emotion": "loneliness",
  "emotion_intensity": "moderate",
  "response_intent": "comfort",
  "expression": "reassure"
}
```

- `user_emotion`: unknown, neutral, anxiety, sadness, loneliness, shame, anger, overwhelmed, relief, joy, mixed 중 하나. 감정에 대한 불확실한 단서이며 진단이 아니다.
- `emotion_intensity`: unknown, low, moderate, high 중 하나. 임상 점수나 검증한 강도 척도가 아니다.
- `response_intent`: greet, listen, empathize, comfort, clarify, explore, inform, encourage, celebrate, positive_surprise, repair, close, safety 중 하나.
- `expression`: 아래 8개 ID 중 하나.

기존 OpenAI `response_format`의 엄격한 JSON Schema에 필수 필드와 enum을 추가했다. [OpenAI Docs의 Structured Outputs 안내](https://developers.openai.com/api/docs/guides/structured-outputs?api-mode=chat)를 참고했다. 새 호출이나 SDK 변경은 추가하지 않았다.

## 표정과 이미지

| ID | 기존 이미지 | 역할 |
|---|---|---|
| neutral | counselor_profile_neutral.png | 중립적 경청, 정보 전달, 불명확한 경우 |
| careful | counselor_profile_careful.png | 어려움에 대한 조심스러운 공감 |
| reassure | counselor_profile_reassure.png | 위로와 정서적 지지 |
| sad | counselor_profile_sad.png | 슬픔·상실·외로움 인정 |
| surprised | counselor_profile_surprised.png | 긍정적이고 예상 밖인 사건 |
| thinking | counselor_profile_thinking.png | 상황 탐색과 성찰 |
| warm_smile | counselor_profile_warm_smile.png | 노력 인정과 격려 |
| profile | counselor_profile.png | 첫인사와 성취 축하 |

모든 파일은 `assets/npc_images`에 이미 있던 이미지다. 새 이미지를 만들거나 원본 디자인을 바꾸지 않았다. Dart에서는 `warmSmile`이라는 enum 이름을 쓰지만 API와 매핑할 때의 ID는 `warm_smile`이다. 예전 규칙을 쓰던 코드의 호환 이름은 내부 별칭으로만 남겼다.

## 선택을 제한하는 규칙

모델 프롬프트는 감정의 모방보다 상담사의 반응 의도를 우선한다. 위로와 탐색, 놀라운 좋은 소식과 오랫동안 바라던 성취를 구분한다. 예시 문장이나 특정 키워드를 고정해서 표정을 고르지 않는다.

서버와 앱 모두 다음과 같은 명백한 불일치를 보수적으로 제한한다.

- 불안·슬픔·외로움·수치심·분노·버거움을 추정했는데 밝은 축하나 놀람을 선택하면 슬픔 또는 조심스러운 공감으로 바꾼다.
- 강한 부정 정서에는 격려의 큰 미소도 제한한다.
- `surprised`는 joy와 positive_surprise일 때만 허용한다. 충격적인 나쁜 경험에는 사용하지 않는다.
- `profile`은 greet 또는 celebrate일 때만 허용한다.
- 앱의 안전 분기가 주의 또는 위기 수준이면 모델의 선택보다 먼저 neutral을 적용한다.

이 검사는 모델이 반환한 단서의 일관성을 확인한다. 모델이 사용자의 맥락 자체를 잘못 이해하는 모든 경우를 감지한다고 보장하지 않는다. careful의 땀방울과 surprised의 입 모양은 제한적으로 사용하도록 프롬프트에 명시했다.

## 표시 상태와 전환

- 적응형 첫인사는 profile, 고정형은 neutral이다.
- 발화를 보내고 생성이 시작되면 thinking으로 대기 상태를 표시한다. 이미 확정된 이전 답변의 말풍선 표정은 그대로 둔다.
- 생성 중에는 이전 얼굴과 무관하게 thinking을 바로 표시한다. 답변이 매우 빨리 오면 같은 화면 갱신에서 최종 표정으로 정리될 수 있다.
- 생성 대기가 길어져도 thinking 표시를 무한히 유지하지 않도록 12초 후 neutral로 돌아간다. 실제 모델 요청에는 기존의 8초 제한과 대체 응답 처리가 별도로 있다.
- 답변이 확정되면 Provider에서 메시지 ID별 표정을 확정하고 화면은 그 값을 직접 읽는다. 대기 표정은 이 기록에 넣지 않는다. 이전 말풍선은 당시 표정을 유지한다.

`CounselorAvatar`는 64px 크기의 원 안에서 같은 비율과 중심 정렬로 이미지를 표시한다. 전환 시간은 300ms이고 같은 이미지에는 다시 애니메이션을 걸지 않는다. 화면 크기나 말풍선 위치를 표정에 따라 바꾸지 않는다. 8개 파일이 모두 1024×1024임을 확인했고 동일한 원형 프레임으로 렌더링해 확인했다. 원본마다 다른 손 모양과 세부 얼굴 선은 유지한다.

이미지를 미리 로드하고 전환 중 빈 프레임이 생기지 않도록 이전 이미지를 함께 그린다. OS의 모션 감소 또는 접근성 탐색 설정이 켜져 있으면 전환 시간을 0으로 한다. 무작위나 주기적인 표정 변경 타이머는 없다. 12초 타이머는 장시간 생성 대기 상태만 관리한다.

## 실패와 응답 경합

- 잘못되거나 누락된 표정 ID는 neutral이다. 정상적인 상담 본문을 거절하지 않는다.
- 감정·의도의 값이 잘못되면 unknown/listen으로 바꾼다. 본문의 필수 형식과 상담 정책 검증은 유지한다.
- JSON 전체가 잘못되거나 본문 검증에 실패하면 기존 규칙 기반 응답(A)을 사용한다. 버려진 모델 출력의 표정은 쓰지 않는다.
- 모델 없는 응답은 확정된 발화 행위로만 제한적인 기본 표정을 고른다. 일반적인 탐색 질문은 neutral이고, 구체적인 성찰 목표가 있는 질문만 thinking을 사용한다. 사용자 감정을 추가 API나 새 키워드 분류로 추정하지 않는다.
- 요청 이미지가 실패하면 neutral 이미지, 그것도 실패하면 기본 인물 아이콘을 표시한다.
- 전송 중 재전송을 막고 요청마다 번호를 둔다. 새 세션이나 화면 종료 때 대기 타이머를 취소한다. 타임아웃 뒤 늦게 도착한 원래 응답은 새 표정을 바꾸지 못한다.
- 오류 때 생성 표시를 끝내고 기존 상담 오류 또는 대체 응답 경로를 따른다. 표정 오류를 채팅 내용으로 노출하지 않는다.

## 감정 정보의 보관

감정과 의도 추정은 서버 응답에 포함되지만 현재 턴을 표시하는 동안만 사용한다. 앱 Provider에는 정리한 표정만 둔다. `CounselingMessage`, `counseling_sessions`, `counseling_transcripts`, 기기의 원문 로그에 감정·강도·의도 필드를 추가하지 않았다. 진단이나 다음 상담의 사용자 사실로 바꾸지도 않는다. 운영 로그에는 채택한 표정 ID만 추가하며 감정·강도·의도 추정이나 모델 원문은 추가로 출력하지 않는다.

화면과 음성에는 `statement`와 `question`으로 만든 답변만 전달한다. 표정 ID, 감정 분류, 응답 의도, 분석 과정은 채팅에 표시하지 않는다.

## 고정형과 적응형

기본값은 adaptive다. 기존 Flutter 실행 옵션에 다음 중 하나를 추가할 수 있다.

```text
--dart-define=COUNSELING_AVATAR_MODE=adaptive
--dart-define=COUNSELING_AVATAR_MODE=static
```

Dart 코드에서 `ChatPage(avatarMode: AvatarMode.static)`처럼 주입할 수도 있다. 모드는 화면에서만 사용하며 API 요청에 넣지 않는다. 두 모드는 같은 상담 프롬프트, 요청 구성, 응답 검증을 쓴다. 연구용 배정, 설문, 통계 수집 기능은 만들지 않았다. dart-define을 바꿀 때는 해당 옵션으로 다시 실행해야 한다.

## 변경한 주요 파일

| 파일 | 내용 |
|---|---|
| backend/app/routers/counseling_respond.py | respond_v18 표정 지침과 엄격한 응답 스키마 |
| backend/app/schemas/counseling_respond.py | 표시용 enum, 잘못된 값의 복구, 부적절한 표정 제한 |
| lib/features/counseling/llm_led/llm_led_output.dart | 기존 본문을 유지하면서 표시용 정보 읽기 |
| lib/features/counseling/counseling_provider.dart | 검증에서 채택한 표정만 반영, A 경로와 안전 분기 |
| lib/chatbot/affective/affect_signal.dart | 8개 표정 ID와 호환 별칭 |
| lib/chatbot/affective/avatar_asset_resolver.dart | 8개 기존 이미지 매핑 |
| lib/chatbot/affective/empathic_presentation.dart | 표시용 정보의 제한, 모드, 모델 없는 응답의 기본값 |
| lib/chatbot/ui/counselor_avatar.dart | 크기 고정, 페이드, 접근성, 이미지 실패 대체 |
| lib/chatbot/chatbot_main.dart | 선로딩, 대기 상태, 응답별 표정, 요청 순서 관리 |
| tools/demo/preflight.sh | 기대 프롬프트를 respond_v18로 갱신 |

예전 `AffectSignalDetector`와 `AffectiveAdapter`는 관련 코드와 과거 규칙 테스트를 위해 남겼다. 현재 상담 화면에서 표정을 선택하는 경로에는 연결하지 않는다.

## 검증

- 백엔드: 정확히 8개 ID를 반환하는 스키마, 잘못된 값이 본문을 막지 않는지, 민감한 정서와 밝은 얼굴의 불일치 제한
- 앱 단위: 같은 감정에 다른 의도·표정, 채택하지 않은 모델 출력 배제, 위기 분기 우선, 내부 추정이 본문에 없는지
- 화면: 같은 크기의 8개 이미지, 300ms 전환, 같은 표정 유지, 모션 감소, 이미지 이중 실패, 빠른·느린 응답, 이전 감정 표정과 생성 상태의 분리, 재전송 차단, 늦은 이전 응답 무시, 모드에 따른 요청 동일성
- 실제 LLM: 사용자 자료를 읽거나 저장하지 않고 합성 상황을 호출해 구조화 응답과 표정 구분을 확인

최종 결과: Flutter 상담 테스트 1,073개 통과(기존 1개 제외), 백엔드 테스트 64개 통과, 정적 분석 문제 없음. 실제 LLM 합성 점검은 12가지 입력 문장에 총 21회 요청했다. 최종 위로·탐색·긍정적 놀라움 응답 3개는 `test/counseling/regression/fixtures/empathic_expression_respond_v18.json`에 남기고 앱의 기존 본문 검증기로도 확인했다. 화면 검토는 위젯 렌더링으로 했으며 사용자 시뮬레이터나 백엔드 실행을 중단하지 않았다.

자동 테스트와 소수의 합성 예시는 지각된 공감이나 임상적 적절성의 검증이 아니다. 실제 대화에서 본문과 표정이 어울리는지는 사용자 평가와 전문가 검토가 필요하다. 표정이 항상 바뀌어야 한다거나 예시마다 특정 얼굴이 유일한 정답이라고 보지는 않는다.

앱을 Hot Restart하고 백엔드에도 새 코드를 반영하면 기본 적응형 경로를 쓸 수 있다. 구형 백엔드가 표정 정보를 보내지 않으면 새 앱은 본문을 유지하고 neutral로 표시한다. 스트리밍 출력은 현재 상담 API에서 사용하지 않으며, 이후 도입할 때도 표정만 기다리느라 본문 출력을 늦추지 않는 원칙을 따른다.

## 대기 표정과 최종 표정 분리 수정

일반적인 대체 질문까지 thinking으로 표시하던 범위를 줄였다. 화면의 대기 표정 캐시를
최종 메시지 표정으로 사용하지 않고, Provider의 메시지 ID별 확정 값을 읽도록 바꿨다.
답변이 도착하면 저장 완료를 기다리지 않고 먼저 알리며, `isAwaitingAssistant`로 실제 생성
대기와 저장 중인 상태를 구분한다. 답변이 이미 있으면 생성 중 말풍선을 더 표시하지 않는다.

회귀 테스트는 거절된 LLM 응답 뒤의 대기 thinking 제거, 실제 최종 Image의 교체,
저장 지연 중 답변·표정의 우선 표시, 이전 메시지 표정 유지와 세션 초기화를 확인한다.
LLM이 최종 탐색 답변에 thinking을 명시했다면 같은 얼굴을 유지할 수 있으며 억지로
다른 감정으로 바꾸지 않는다. `LLM_LED` 로그의 expression은 채택된 모델 표정이며,
대체 응답을 썼다면 null이다.

## 일반 확인 질문과 숙고를 구분하는 수정 (respond_v19)

기존 로그에서 공감 뒤 보통의 open_question을 붙인 응답도 thinking으로 반복 선택된 것을 확인했다.
이를 화면 문제와 구분해 모델의 의도 분류를 수정했다. clarify는 아직 말하지 않은 상황이나 걱정을
확인하는 질문이고, explore는 근거·관점·선택지·영향을 실제로 비교하거나 숙고하는 답변이다.
질문이 있다는 이유만으로 thinking을 선택하지 않도록 시스템 프롬프트와 응답 스키마의 설명에
기준을 명시했다.

서버와 앱도 thinking과 의도의 불일치를 제한한다. empathize/clarify에서 불안은 careful,
슬픔·외로움은 sad, comfort는 reassure, 근거 없는 선택은 neutral로 조정한다.
explore/thinking은 유지한다. 특정 단어·금융 주제·턴 번호를 표정에 하드코딩하지 않았다.

실제 7주차 앱 요청과 같은 컨텍스트로 합성 사례 5개를 호출했다. 보통의 공감·확인 3개는 careful,
사실과 예상의 비교는 thinking, 위로 요청은 reassure로 구분됐고 앱의 기존 본문 검증도 통과했다.
합성 응답은 `test/counseling/regression/fixtures/empathic_expression_respond_v19.json`에 남겼다.
`LLM_LED` 로그에는 채택한 표정과 prompt_version을 남겨 적용 버전을 확인할 수 있다.
