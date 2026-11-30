**Mindrium 임상 사용 전 코드 검토**

검토일: 2026년 11월 26일(KST). 대상: unlock-all-conditions 브랜치의 현재 작업 파일. 앞선 대화에서 수정한 주차 조건과 로컬 날짜 분리 코드도 포함했습니다.

이번 검토는 코드, 설정, 자동 테스트, 가짜 DB와 가짜 API를 사용한 재현을 바탕으로 합니다. 실제 환자 자료, 운영 서버의 설정과 접근 통제, 실제 배포 앱, 실기기 동작, 연구계획서와 외부 의료진 모니터링 체계는 검증하지 않았습니다. 제품 코드는 이번 검토에서 수정하지 않았습니다.

우선순위는 수정 순서를 정하기 위한 개발 검토 분류입니다. 정식 임상 위험 등급이나 인허가 적합성 판정은 아닙니다. 긴급은 임상 배포 전에 우선 차단할 문제, 높음은 기록·치료 흐름·이용 가능성에 직접 영향을 주는 문제, 확인은 임상 계획이나 집계 정의를 확정해야 하는 항목입니다.

**검사 결과**

- flutter analyze --no-pub: 문제 없음.
- flutter test --no-pub: 저장소의 Flutter 테스트 18개 통과.
- .venv/bin/python -m pytest backend/tests -q: 서버 테스트 12개 통과. 서버를 실제 호출하는 backend/app/test_api*.py는 실행하지 않았습니다.
- 별도 임시 재현: 계정 간 교육 진도 공유, 로거 동시 저장 시 두 기록 생성, 동일 이완 기록의 완료 동시 요청 시 두 번 집계, 최초 완료 POST의 진행도 동기화 누락, 설문·완료 스키마의 잘못된 입력 허용, 비밀번호 재설정 날짜 예외를 확인했습니다.
- 기존 테스트의 통과는 아래 오류가 없다는 근거가 아닙니다. 현재 테스트가 해당 상황을 검사하지 않기 때문입니다.

**발견한 문제**

| 번호 | 우선순위 | 항목 | 확인 방법 |
|---|---|---|---|
| 1 | 긴급 | 배포 빌드에서도 HTTP로 환자 데이터를 보낼 수 있음 | 코드 확인 |
| 2 | 긴급 | 미전송 화면 사용 시간이 다른 환자 계정에 저장될 수 있음 | 코드 확인 |
| 3 | 높음 | 교육 진도가 환자 간에 공유됨 | 모의 테스트로 재현 |
| 4 | 긴급 | 알림과 위치 설정의 로컬 캐시가 환자별로 분리되지 않음 | 코드 확인 |
| 5 | 긴급 | 일기 응답 원문이 콘솔 로그에 남음 | 코드 확인 |
| 6 | 높음 | 이완 저장 실패 후에도 화면에서 완료 처리함 | 코드 확인 |
| 7 | 높음 | 완료된 이완을 최초 POST로 저장하면 치료 진행도에 반영되지 않음 | 모의 테스트로 재현 |
| 8 | 높음 | 한 번 수행한 이완이 중복 저장되거나 두 번 집계될 수 있음 | 모의 테스트로 재현 |
| 9 | 높음 | 치료 완료와 시간 입력을 서버가 충분히 검증하지 않음 | 스키마 허용을 재현하고 경로 확인 |
| 10 | 긴급 | 설문 원본을 덮어쓰며 응답과 합계도 검증하지 않음 | 덮어쓰기는 코드 확인, 잘못된 입력 허용은 재현 |
| 11 | 긴급 | 가입 동의의 내용과 시각을 서버에서 확인할 수 없음 | 앱과 서버 코드 확인; 외부 시스템은 미확인 |
| 12 | 프로토콜 확인 | PHQ-9 자해 관련 응답 뒤에도 일반 설문 흐름으로 넘어감 | 앱 코드 확인; 외부 의료진 대응은 미확인 |
| 13 | 높음 | 완료한 오늘의 일기가 새 기기나 로컬 상태 초기화 후 미완료로 보일 수 있음 | 코드 확인 |
| 14 | 높음 | 진행도 조회만으로 기존 치료 일정이 변경됨 | 최근 수정한 코드 포함, 코드 확인 |
| 15 | 높음 | 평가용 기능 잠금 해제가 임상 빌드 기본값으로 남음 | 코드 확인 |
| 16 | 높음 | 동시 토큰 갱신 때문에 정상 저장 요청이 실패할 수 있음 | 코드 확인 |
| 17 | 높음 | 비밀번호 재설정이 정상적으로 끝나지 않을 수 있음 | 날짜 예외 재현, 이메일 미발송은 코드 확인 |
| 18 | 긴급 조건부 | 운영 비밀키가 빠져도 알려진 기본값으로 서버가 실행됨 | 설정 코드 확인; 운영 비밀키 값은 점검하지 않음 |
| 19 | 확인 | 앱과 서버의 날짜 및 주간 집계 기준이 다름 | 코드 확인 |
| 20 | 높음 | 위치나 알림 권한을 거부하면 앱의 핵심 화면도 차단됨 | 코드 확인; 프로토콜 요구는 미확인 |
| 21 | 높음 | 필수 DB 인덱스가 없어도 서버가 정상 상태로 표시됨 | 코드 확인 |

**1. 배포 빌드에서도 HTTP로 환자 데이터를 보낼 수 있음**

우선순위: 긴급. 확인 방법: 코드 확인.

ApiClient가 특정 API 서버의 평문 HTTP를 배포 모드에서도 허용합니다. Android 설정에도 같은 예외가 있습니다. 이 주소를 쓰는 빌드라면 토큰, 설문, 일기, 위치가 전송 중 암호화되지 않습니다. 실제 배포 앱의 통신을 캡처한 것은 아니므로 운영 중 평문 전송 여부는 별도로 확인해야 합니다.

권고: 임상 빌드는 HTTPS만 허용하고 예외를 제거합니다. 외부 가입 플랫폼 URL도 HTTPS인지 시작 시 검증합니다. 배포 산출물에서 실제 통신을 확인합니다.

근거: [lib/data/api/api_client.dart:45](../lib/data/api/api_client.dart#L45), [android/app/src/main/res/xml/network_security_config.xml:5](../android/app/src/main/res/xml/network_security_config.xml#L5).

**2. 미전송 화면 사용 시간이 다른 환자 계정에 저장될 수 있음**

우선순위: 긴급. 확인 방법: 코드 확인.

screen_time_pending_sessions와 screen_time_session_start가 기기 공통 키입니다. 대기 항목에 환자 식별자가 없고, 전송할 때 현재 토큰을 사용합니다. A가 사용한 뒤 로그아웃하고 B가 로그인하면 A의 대기 기록이 B에게 귀속될 수 있습니다. 앱 시작부터 로그인 이전 시간도 추적하므로 치료 사용 시간과 앱 전체 실행 시간이 섞일 수 있습니다.

권고: 기록을 만들 때 환자를 고정하고, 환자별 대기열을 둡니다. 로그아웃과 계정 전환 시 세션을 닫고, 로그인 전 시간은 별도로 처리합니다. 강제 종료 복구는 마지막 활동 확인 시각까지만 인정하도록 검토합니다. 현재 복구는 다음 실행까지의 전체 간격을 사용 시간으로 잡을 수 있습니다.

근거: [lib/features/screen_time/screen_time_tracker.dart:25](../lib/features/screen_time/screen_time_tracker.dart#L25), [lib/features/screen_time/screen_time_tracker.dart:62](../lib/features/screen_time/screen_time_tracker.dart#L62), [lib/features/screen_time/screen_time_tracker.dart:160](../lib/features/screen_time/screen_time_tracker.dart#L160).

**3. 교육 진도가 환자 간에 공유됨**

우선순위: 높음. 확인 방법: 모의 테스트로 재현.

현재 호출되는 EduProgress는 edu.global 아래에 진도를 저장합니다. A의 진도 7을 저장하고 로그인 식별자를 B로 바꾼 뒤 같은 진도를 읽으면 7이 반환됐습니다. 계정별 EduLocalProgress가 존재하지만 해당 교육 화면은 공통 저장 클래스를 씁니다.

권고: 교육 화면과 진도 위젯을 환자별 저장 방식으로 통일합니다. 식별자가 없을 때는 공통 환자 공간을 쓰지 않도록 합니다.

근거: [lib/utils/edu_progress.dart:91](../lib/utils/edu_progress.dart#L91), [lib/features/menu/education/education_screen.dart:123](../lib/features/menu/education/education_screen.dart#L123).

**4. 알림과 위치 설정의 로컬 캐시가 환자별로 분리되지 않음**

우선순위: 긴급. 확인 방법: 코드 확인.

알림은 공통 storageKey에 저장되며 주소와 좌표도 JSON에 포함됩니다. 알림 서버 조회가 실패하면 공통 로컬 값을 화면과 예약에 사용합니다. 로그아웃 함수는 토큰과 세션 식별자만 지우며 알림 예약과 이 캐시를 정리하지 않습니다. 따라서 계정 전환과 서버 장애가 겹치면 이전 환자의 설정을 보여주거나 예약할 수 있습니다.

권고: 알림 캐시와 예약을 환자별로 분리하고 로그아웃 시 해당 환자 예약을 취소합니다. 다른 환자의 캐시를 장애 대체값으로 사용하지 않습니다. 위치 캐시는 암호화와 보관 기간을 정합니다.

근거: [lib/features/alarm/alarm_notification_service.dart:244](../lib/features/alarm/alarm_notification_service.dart#L244), [lib/features/alarm/alarm_settings_screen.dart:246](../lib/features/alarm/alarm_settings_screen.dart#L246), [lib/data/api/auth_api.dart:60](../lib/data/api/auth_api.dart#L60).

**5. 일기 응답 원문이 콘솔 로그에 남음**

우선순위: 긴급. 확인 방법: 코드 확인.

캐릭터 화면이 /diaries 응답 전체를 debugPrint로 출력합니다. 응답에는 일기 내용과 추가 정보가 포함될 수 있습니다. debugPrint는 이름과 달리 배포 모드에서도 출력될 수 있습니다. 알림 예약 로그에도 알림 이름이 포함됩니다.

권고: 민감한 응답과 알림 문구의 원문 출력을 제거하고, 필요한 장애 기록에는 사건 코드와 최소 식별값만 남깁니다. 실제 배포 앱의 기기 로그도 검사합니다.

근거: [lib/features/menu/archive/character_battle.dart:236](../lib/features/menu/archive/character_battle.dart#L236), [lib/features/alarm/alarm_notification_service.dart:1174](../lib/features/alarm/alarm_notification_service.dart#L1174).

**6. 이완 저장 실패 후에도 화면에서 완료 처리함**

우선순위: 높음. 확인 방법: 코드 확인.

이완 플레이어의 _saveOnce는 저장 예외를 로그만 남기고 끝냅니다. _finalSaved는 서버 성공 전에 true가 됩니다. 이어서 완료 콜백이 실행되고 홈의 로컬 완료값도 true가 됩니다. 오프라인이나 타임아웃이면 환자는 완료를 보지만 서버에는 기록이 없을 수 있으며, 최종 저장 재시도도 막힐 수 있습니다.

권고: 서버에 저장됨, 기기에 저장되어 전송 대기 중, 저장 실패를 나눕니다. 환자와 세션이 고정된 재전송 대기열을 만들고 서버 확인 후 완료 상태를 확정합니다.

근거: [lib/features/menu/relaxation/cue_sheet_practice_player.dart:591](../lib/features/menu/relaxation/cue_sheet_practice_player.dart#L591), [lib/features/menu/relaxation/cue_sheet_practice_player.dart:606](../lib/features/menu/relaxation/cue_sheet_practice_player.dart#L606), [lib/features/menu/relaxation/relaxation_noti.dart:206](../lib/features/menu/relaxation/relaxation_noti.dart#L206).

**7. 완료된 이완을 최초 POST로 저장하면 치료 진행도에 반영되지 않음**

우선순위: 높음. 확인 방법: 모의 테스트로 재현.

create_relaxation_task는 종료 시각과 재생 시간이 있는 기록을 저장해도 진행도 동기화를 호출하지 않습니다. 반영은 PUT 경로에만 있습니다. 중간 저장이 실패해서 완료 시 첫 저장이 POST가 되는 상황에서 기록과 주차 횟수가 어긋납니다. 모의 호출에서 완료 기록은 생겼지만 진행도 동기화 횟수는 0이었습니다.

권고: POST와 PUT이 같은 완료 전환 함수를 사용하도록 합니다. 최초 저장이 완료 상태인 경우도 반드시 검증합니다.

근거: [backend/app/routers/relaxation_tasks.py:337](../backend/app/routers/relaxation_tasks.py#L337), [backend/app/routers/relaxation_tasks.py:400](../backend/app/routers/relaxation_tasks.py#L400).

**8. 한 번 수행한 이완이 중복 저장되거나 두 번 집계될 수 있음**

우선순위: 높음. 확인 방법: 모의 테스트로 재현.

로거의 두 saveLogs가 겹치면 둘 다 relax_id가 없는 상태로 POST를 시작합니다. 모의 API에서 한 세션의 동시 저장으로 두 기록이 생성됐습니다. 서버 역시 기존 완료 상태를 읽은 뒤 기록을 갱신하고 횟수를 올리므로, 같은 미완료 기록에 완료 PUT 두 개가 겹치면 동기화가 두 번 호출됐습니다.

권고: 클라이언트에서 저장 요청을 순서대로 처리하고 처음부터 고유 세션 ID를 부여합니다. 서버에는 중복 방지 키와 완료 상태를 한 번만 바꾸는 조건을 둡니다. 기록 저장과 횟수 반영의 일부 실패도 복구할 수 있어야 합니다.

근거: [lib/features/menu/relaxation/relaxation_logger.dart:84](../lib/features/menu/relaxation/relaxation_logger.dart#L84), [backend/app/routers/relaxation_tasks.py:429](../backend/app/routers/relaxation_tasks.py#L429), [backend/app/routers/relaxation_tasks.py:492](../backend/app/routers/relaxation_tasks.py#L492).

**9. 치료 완료와 시간 입력을 서버가 충분히 검증하지 않음**

우선순위: 높음. 확인 방법: 스키마 허용을 재현하고 경로 확인.

클라이언트가 total_stages=1, last_stage_idx=1, completed=true로 만든 교육 세션을 스키마가 허용합니다. 이완도 시작과 종료 시각이 같은데 로그에는 1초를 적은 요청이 허용됩니다. 주차 교육 길이, 현재 접근 가능한 주차, 로그 시간과 실제 시간의 관계를 서버에서 일관되게 검증하는 흐름이 부족합니다.

권고: 임상 프로토콜과 콘텐츠 버전을 서버에서 정하고 허용 주차, 단계 수, 완료 기준, 미래 시각과 시간 역전을 검사합니다. 클라이언트 시각과 서버 수신 시각을 별도로 보관합니다.

근거: [backend/app/schemas/edu_session.py:78](../backend/app/schemas/edu_session.py#L78), [backend/app/routers/edu_sessions.py:393](../backend/app/routers/edu_sessions.py#L393), [backend/app/schemas/relaxation.py:13](../backend/app/schemas/relaxation.py#L13).

**10. 설문 원본을 덮어쓰며 응답과 합계도 검증하지 않음**

우선순위: 긴급. 확인 방법: 덮어쓰기는 코드 확인, 잘못된 입력 허용은 재현.

before_survey와 after_survey는 같은 type을 다시 제출하면 기존 응답을 교체합니다. 변경 전 원본과 변경 사유를 보존하는 코드가 없습니다. SurveyCreate는 answers=None이나 문항 수 1개, 점수 99, 합계 음수도 허용했습니다. 동시 제출은 사용자 문서의 설문 목록 전체를 덮어쓰므로 다른 설문까지 유실할 수 있습니다.

권고: 설문별 스키마로 문항 수와 응답 범위를 검사하고 합계는 서버에서 계산합니다. 최초 원본, 재평가, 정정을 구분하고 이전 버전과 사유를 보존합니다. 평가 시점과 프로토콜 버전도 고정합니다.

근거: [backend/app/schemas/user.py:36](../backend/app/schemas/user.py#L36), [backend/app/routers/user_data.py:146](../backend/app/routers/user_data.py#L146), [backend/app/routers/user_data.py:175](../backend/app/routers/user_data.py#L175).

**11. 가입 동의의 내용과 시각을 서버에서 확인할 수 없음**

우선순위: 긴급. 확인 방법: 앱과 서버 코드 확인; 외부 시스템은 미확인.

약관 화면의 동의 체크는 화면 상태로만 존재하고 다음 화면에는 이메일과 비밀번호만 전달합니다. 가입 스키마에는 동의 항목, 문서 버전, 동의 시각이 없습니다. 이 저장소의 가입 흐름만으로는 어떤 문서에 언제 동의했는지 입증하기 어렵고, 직접 API 가입 요청에서는 동의가 확인되지 않습니다. 외부 플랫폼에서 별도로 증빙하는지는 확인하지 못했습니다.

권고: 서비스 동의와 임상 연구 동의를 구분합니다. 동의 문서 버전과 항목별 동의, 서버 수신 시각, 철회 및 재동의 이력을 보관하고 서버에서 확인합니다. 연구 동의는 임상 계획과 연구기관 절차에 맞춥니다.

근거: [lib/features/auth/terms_screen.dart:22](../lib/features/auth/terms_screen.dart#L22), [lib/features/auth/terms_screen.dart:236](../lib/features/auth/terms_screen.dart#L236), [backend/app/schemas/auth.py:29](../backend/app/schemas/auth.py#L29).

**12. PHQ-9 자해 관련 응답 뒤에도 일반 설문 흐름으로 넘어감**

우선순위: 프로토콜 확인. 확인 방법: 앱 코드 확인; 외부 의료진 대응은 미확인.

사전 PHQ-9에 자해 관련 문항이 있고, 모든 문항에 답했는지만 검사한 뒤 GAD-7 화면으로 이동합니다. 해당 문항의 응답에 따른 안내나 의료진 확인을 요청하는 분기는 이 경로에 없습니다. 앱 밖에서 의료진이 즉시 확인하는 체계가 있는지는 이 저장소로 알 수 없습니다.

권고: 연구 책임자가 위험 응답의 처리, 의료진 확인 시점, 연락 수단, 담당자 부재 시 대응을 정하도록 합니다. 임계값과 치료 중단 여부를 개발자가 임의로 정하지 않습니다.

근거: [lib/features/other/before_survey.dart:44](../lib/features/other/before_survey.dart#L44), [lib/features/other/before_survey.dart:54](../lib/features/other/before_survey.dart#L54).

**13. 완료한 오늘의 일기가 새 기기나 로컬 상태 초기화 후 미완료로 보일 수 있음**

우선순위: 높음. 확인 방법: 코드 확인.

TodayTaskProvider는 서버의 has_diary_today를 사용하지 않고 _diaryDone을 false로 시작합니다. 이후 서버에서 가져오는 것은 미완료 초안뿐입니다. 오늘 완료한 일기가 있어도 로컬 완료값이 없으면 완료 상태를 복원하지 못합니다. 최근 수정에서 기존 공통 날짜를 무시하도록 했기 때문에 업데이트 직후에도 이 문제가 드러날 수 있습니다.

권고: 오늘의 할 일 전용 완료 기록을 서버에서 조회하고 날짜 및 환자 기준으로 복원합니다. 미완료 초안과 완료 기록을 함께 판단하도록 합니다. 앱 업데이트, 재설치, 기기 변경을 시험합니다.

근거: [lib/data/today_task_provider.dart:29](../lib/data/today_task_provider.dart#L29), [lib/data/today_task_provider.dart:189](../lib/data/today_task_provider.dart#L189), [backend/app/routers/diaries.py:700](../backend/app/routers/diaries.py#L700), [lib/data/today_task_local_state_store.dart:8](../lib/data/today_task_local_state_store.dart#L8).

**14. 진행도 조회만으로 기존 치료 일정이 변경됨**

우선순위: 높음. 확인 방법: 최근 수정한 코드 포함, 코드 확인.

최근 추가한 _find_effective_progress의 조회 경로는 _reconcile_progress를 호출합니다. 이 과정에서 사용자 완료 정보와 다음 주차를 만들거나 미완료 주차 시작 시각을 수정합니다. 이미 활동 기록이 있는 미완료 주차의 시작을 뒤로 옮기면 그 전에 한 수행 기록과 일정의 관계가 달라질 수 있습니다. 조회 전후 변경 사유를 보존하는 이력도 없습니다.

권고: 기존 자료의 날짜 보정은 버전과 대상, 변경 전후 값, 승인 기록이 있는 명시적인 이전 절차로 분리합니다. 정상적인 자정 주차 전환과 과거 기록 보정을 구분합니다. 실제와 같은 익명 자료로 영향 범위를 검증합니다.

근거: [backend/app/routers/treatment_progress.py:131](../backend/app/routers/treatment_progress.py#L131), [backend/app/routers/treatment_progress.py:252](../backend/app/routers/treatment_progress.py#L252), [backend/app/routers/treatment_progress.py:235](../backend/app/routers/treatment_progress.py#L235).

**15. 평가용 기능 잠금 해제가 임상 빌드 기본값으로 남음**

우선순위: 높음. 확인 방법: 코드 확인.

교육 탭의 모든 주차 열기는 꺼졌지만 2주차 불안 완화 기능, 4주차 도움이 되는 생각, 6주차 해결 기능의 잠금은 기본값이 false입니다. 프로토콜이 단계별 접근을 전제로 한다면 배포 옵션 누락만으로 치료 순서가 달라질 수 있습니다.

권고: 평가와 임상 빌드를 별도로 구성합니다. 임상 빌드는 필요한 조건을 기본적으로 켜고 배포 검사에서 프로토콜 설정을 검증합니다. 실제 임상에서 어떤 기능을 언제 열지는 연구팀이 확정해야 합니다.

근거: [lib/navigation/screen/home_screen.dart:33](../lib/navigation/screen/home_screen.dart#L33), [lib/contents/before_sud_screen.dart:24](../lib/contents/before_sud_screen.dart#L24), [lib/features/menu/archive/sea_archive_page.dart:16](../lib/features/menu/archive/sea_archive_page.dart#L16).

**16. 동시 토큰 갱신 때문에 정상 저장 요청이 실패할 수 있음**

우선순위: 높음. 확인 방법: 코드 확인.

각 ApiClient의 401 처리에서 독립적으로 /auth/refresh를 호출합니다. 서버는 갱신 토큰을 한 개의 해시로 교체하며, 검증과 교체가 한 번의 조건부 갱신으로 묶이지 않습니다. 여러 API 요청의 만료가 겹치면 토큰 교체 충돌 또는 이미 교체된 토큰으로 인한 401이 생길 수 있습니다. 서로 다른 기기의 로그인도 한 개의 갱신 상태를 공유합니다.

권고: 갱신은 앱 전체에서 하나의 요청으로 합치고 모든 대기 요청이 그 결과를 사용하게 합니다. 서버에서도 기존 토큰 해시와 일치할 때만 교체하며, 여러 기기 사용 정책을 정합니다.

근거: [lib/data/api/api_client.dart:138](../lib/data/api/api_client.dart#L138), [backend/app/routers/auth.py:287](../backend/app/routers/auth.py#L287).

**17. 비밀번호 재설정이 정상적으로 끝나지 않을 수 있음**

우선순위: 높음. 확인 방법: 날짜 예외 재현, 이메일 미발송은 코드 확인.

reset/start는 토큰 해시를 저장하고 성공 응답을 주지만 이메일을 발송하는 코드가 없습니다. finish에서는 timezone 정보가 없는 DB 시각을 timezone이 있는 현재 시각에서 빼서 TypeError가 발생할 수 있습니다. Mongo 기본 반환 형태를 모사한 테스트에서 이 오류를 재현했습니다.

권고: 실제 메일 발송과 실패 처리를 연결합니다. DB 시각을 ensure_utc로 정규화합니다. 토큰 재사용, 만료, 동시 요청, 계정 탈퇴 후 요청도 검증합니다.

근거: [backend/app/routers/auth.py:345](../backend/app/routers/auth.py#L345), [backend/app/routers/auth.py:391](../backend/app/routers/auth.py#L391), [backend/app/db/mongo.py:8](../backend/app/db/mongo.py#L8).

**18. 운영 비밀키가 빠져도 알려진 기본값으로 서버가 실행됨**

우선순위: 긴급 조건부. 확인 방법: 설정 코드 확인; 운영 비밀키 값은 점검하지 않음.

JWT 비밀키와 갱신 비밀키에 개발용 기본값이 있고 이를 운영에서 거부하는 시작 검증이 없습니다. 실제 운영 환경변수가 올바른지는 확인하지 않았습니다. 누락된 상태로 배포되면 인증을 신뢰할 수 없게 됩니다.

권고: 임상 서버는 비밀키와 DB 설정이 없거나 개발용 값이면 시작을 중단합니다. 비밀 관리 저장소와 교체 절차를 두고 배포 시 설정 누락을 검사합니다.

근거: [backend/app/core/config.py:12](../backend/app/core/config.py#L12), [backend/app/core/config.py:13](../backend/app/core/config.py#L13).

**19. 앱과 서버의 날짜 및 주간 집계 기준이 다름**

우선순위: 확인. 확인 방법: 코드 확인.

치료 잠금과 오늘의 할 일 서버 집계는 KST를 사용하지만 리포트는 DateTime.now와 기기 로컬 날짜를 사용합니다. 리포트의 주는 일요일 시작이며 서버의 일반 주간 통계는 월요일 시작입니다. 이완 집계도 시작 시각을 쓰므로 자정을 걸친 수행을 완료일에 표시하지 않을 수 있습니다. 정의 없이 비교하면 같은 기록의 날짜와 주간 합계가 달라집니다.

권고: 치료 주차, 달력 주, 일일 수행 인정일을 각각 문서로 정의합니다. KST 표시와 서버 집계를 통일하고 해외 시간대, 자정 통과, 기기 시각 변경을 시험합니다.

근거: [lib/features/menu/report/report_screen.dart:47](../lib/features/menu/report/report_screen.dart#L47), [lib/utils/server_datetime.dart:1](../lib/utils/server_datetime.dart#L1), [backend/app/core/utils.py:94](../backend/app/core/utils.py#L94), [backend/app/routers/user_data.py:341](../backend/app/routers/user_data.py#L341).

**20. 위치나 알림 권한을 거부하면 앱의 핵심 화면도 차단됨**

우선순위: 높음. 확인 방법: 코드 확인; 프로토콜 요구는 미확인.

HomeScreen은 위치와 알림 권한을 모두 받은 경우에만 차단 화면을 해제합니다. 알림을 끄거나 위치를 거부한 환자는 교육, 일기, 리포트에도 접근하기 어렵습니다. 권한 상태 조회에 예외가 발생했을 때 차단 화면을 풀어주는 실패 처리도 충분하지 않습니다.

권고: 알림과 위치 기능에만 제한을 적용할지, 연구 참여 필수 조건으로 둘지 임상 계획에서 확정합니다. 필수가 아니라면 핵심 치료는 계속할 수 있도록 대체 흐름을 만듭니다.

근거: [lib/navigation/screen/home_screen.dart:684](../lib/navigation/screen/home_screen.dart#L684), [lib/navigation/screen/home_screen.dart:622](../lib/navigation/screen/home_screen.dart#L622).

**21. 필수 DB 인덱스가 없어도 서버가 정상 상태로 표시됨**

우선순위: 높음. 확인 방법: 코드 확인.

중복을 막는 인덱스를 만드는 데 실패해도 경고만 출력하고 서버가 실행됩니다. /health는 DB 연결과 인덱스 상태를 확인하지 않고 항상 ok를 반환합니다. 인덱스가 빠지면 동일 환자·주차나 기록의 중복 방지 가정이 깨질 수 있고, 배포 시스템이 이 상태를 감지하기 어렵습니다.

권고: 필수 인덱스는 버전이 있는 배포 절차에서 확인하고 실패 시 임상 서버를 서비스 준비 상태로 두지 않습니다. DB, 외부 가입 서비스, 필수 설정을 반영하는 준비 상태 점검과 장애 알림을 둡니다.

근거: [backend/app/main.py:36](../backend/app/main.py#L36), [backend/app/main.py:317](../backend/app/main.py#L317).

**운영과 연구 문서에서 추가로 확인할 사항**

- 임상용 앱·서버·콘텐츠·설문 버전을 특정하고, 요구사항과 위험, 테스트 결과를 연결한 자료가 있는지 확인해야 합니다. 서버의 버전 응답은 현재 고정 문자열이어서 실제 앱·서버 조합을 그 값만으로 특정하기 어렵습니다.
- 임상 기록의 생성, 정정, 삭제, 일정 보정에 변경 전후 값과 수행자, 사유를 남기는 이력이 필요합니다. 검토한 저장 경로에서는 일반 updated_at 중심이며 별도의 감사 이력을 확인하지 못했습니다. 외부 시스템에 있는지는 확인해야 합니다.
- 탈퇴는 사용자 문서를 일부 비식별 처리하지만 환자 식별자, 주소, 설문과 연관 기록의 보관·가명 처리 정책까지 구현한 것은 아닙니다. 임상 기록 보존과 동의 철회 처리는 연구계획과 보관 정책을 먼저 정해야 하며 단순 일괄 삭제로 결정하면 안 됩니다.
- 운영 DB 암호화, 백업과 복구 시험, 최소 권한, 관리자 접근 이력, 장애 모니터링, 제3자 전송 범위는 저장소만으로 확인할 수 없습니다.
- 실제 iOS와 Android의 배포 빌드에서 알림·위치 권한 거부, 앱 강제 종료, 전화·오디오 중단, 네트워크 단절, 시간대 변경, 계정 전환, 서버 부분 실패를 시험해야 합니다.

**권장 수정 순서**

1. HTTPS와 민감 로그, 환자별 저장 공간 및 대기열 분리를 먼저 처리합니다.
2. 서버 저장 성공과 수행 완료를 일치시키고, 중복 요청과 최초 완료 저장을 바로잡습니다.
3. 설문 원본과 동의 이력을 보존하고, 서버 검증 및 완료 상태 복원을 정리합니다.
4. 최근 추가한 기존 주차 일정 보정을 별도의 자료 이전 절차로 분리합니다.
5. 임상 프로토콜에 맞춰 위험 응답 대응, 잠금 조건, 권한 거부 흐름을 확정합니다.
6. 실제 배포 환경에서 위 시나리오의 통합 시험과 복구 시험을 마친 뒤 버전을 고정합니다.

**참고한 공식 자료**

- [OWASP MASVS](https://mas.owasp.org/MASVS/03-Using_the_MASVS/): 모바일 앱의 저장, 인증, 네트워크 등 보안 검토 영역.
- [Flutter debugPrint 문서](https://api.flutter.dev/flutter/rendering/debugPrint.html): debugPrint가 배포 모드에서도 출력될 수 있음을 명시.
- [MongoDB의 날짜 처리 문서](https://www.mongodb.com/docs/languages/python/pymongo-driver/current/data-formats/dates-and-times/): DB에서 읽는 시각의 timezone 처리 방식.
- [FDA 소프트웨어 검증 원칙](https://www.fda.gov/regulatory-information/search-fda-guidance-documents/general-principles-software-validation): 소프트웨어 검증 활동과 증빙을 검토할 때 참고한 자료. 국내 인허가 요건을 대신하는 근거로 사용하지 않았습니다.
