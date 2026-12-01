# 데모 서버 배포 절차

기준: 2026-12-01, 프롬프트 `respond_v16`. 이미지 빌드와 환경 변수 목록은 [`../backend/app/README.md`](../backend/app/README.md)에 있다.
이 문서는 **배포용 OpenAI 키를 개발용과 분리해서** 올리는 순서와 확인 기준을 모은다.

## 0. 현재 데모 서버 구성 (2026-12-01 배포)

| 항목 | 값 |
|---|---|
| 서버 | `115.145.134.180` (x86_64, Docker 27.5) |
| 앱이 부르는 주소 | `http://115.145.134.180:8072` (앱 기본값, `lib/data/api/api_client.dart`) |
| 컨테이너 이름 | `mindrium-demo-backend` (`-p 8072:8070`) |
| 이미지 | `mindrium-backend:v1` |
| 서버의 env 파일 | 배포 계정 홈의 `~/mindrium/.env` (권한 600) |
| MongoDB | 같은 서버 `8063` 포트. 컨테이너에서는 `mongodb://host.docker.internal:8063` |
| DB 이름 | `mindrim` (기존 앱 데이터가 있는 DB) |

**건드리지 않는 것**
- 서버의 `8070` 포트와 `mindrium-backend` 이름의 컨테이너는 기존 서비스다. 데모는 이름과 포트를 따로 쓴다.
- 같은 MongoDB에 다른 프로젝트 DB(`flutter_test`, `dtx_program`, `mindforest` 등)가 함께 있다. `DB_NAME`을 틀리게 쓰면 다른 DB를 읽거나 새 빈 DB가 생긴다.
- `mindrim`에는 실제 사용 계정이 있다. **데모 시드 스크립트(3.4)를 `mindrim`에 실행하지 않는다.**

## 1. 키를 다루는 원칙

| 원칙 | 이유 |
|---|---|
| 배포용 키는 개발용(`backend/app/.env`)과 **다른 키**를 쓴다 | 개발 중 사용량·유출 사고가 데모 서버에 번지지 않게 한다 |
| 키는 서버의 env 파일로만 넣는다. 이미지, 저장소, `docker build --build-arg`, 앱(Flutter)에는 넣지 않는다 | 이미지에 들어간 키는 `docker history`로 꺼낼 수 있다. 앱은 키 없이 백엔드만 부른다 |
| env 파일은 저장소 밖에 두고 권한을 600으로 한다 | 저장소 안의 `*.env`는 `.gitignore`가 막지만, 밖에 두는 편이 안전하다 |
| JWT 비밀 값도 배포용으로 새로 만든다 | 개발 값이 같으면 개발 환경에서 만든 토큰이 서버에서 통할 수 있다 |
| OpenAI 쪽에서 데모 전용 프로젝트를 만들고 월 사용 한도를 건다 | 키가 새거나 반복 호출돼도 비용이 한도에서 멈춘다 |

**키를 바꿔도 코드는 그대로다.** 백엔드는 `OPENAI_API_KEY` 환경 변수만 읽는다(`core/config.py`). 하드코딩된 곳은 없다.
모델 이름(`OPENAI_MODEL`, 기본 `gpt-6-luna`)은 키가 아니라 **계정·프로젝트 권한**에 달려 있어서, 새 키에서 그 모델이 안 열리면 상담이 전부 대체 응답으로 나간다.
그래서 배포 전에 3.2의 점검을 반드시 한다.

## 2. 새 키가 AI 상담에 미치는 범위

- 키를 바꿔도 **AI가 켜지는 계정은 그대로**다. 허용 목록(`internal_account_allowlist.dart`)에 있는 이메일만 B 경로와 원격 표현을 쓴다. 지금은 개발 계정과 데모 계정 `mindrium.demo@example.com`이다.
- 사용 호출은 세 곳이다: `POST /counseling/respond`, `POST /counseling/pattern-intent`, `POST /counseling/realize`. 모두 같은 키를 쓴다.
- 키가 없거나 틀리면 앱은 오류를 보이지 않고 결정론 응답(A)으로 대체한다. **챗봇이 답한다는 것만으로 AI가 정상이라고 판단하지 않는다.** 로그의 `LLM_LED` 그룹이 `direct`인지, 서버 로그에 `counseling_respond: fail reason=...`이 없는지 본다.

## 3. 순서

### 3.1 배포용 env 파일 만들기

```bash
# 저장소 밖 경로에 만든다. 폴더가 없으면 먼저 만든다. 키는 숨김 입력으로 받는다.
mkdir -p ~/secrets && chmod 700 ~/secrets
tools/deploy/init_env.sh ~/secrets/mindrium-demo.env mindrim
```

- 개발용 키와 같은 키를 넣으면 거부한다.
- 같은 이름의 파일이 있으면 덮어쓰지 않는다. 값을 고칠 때는 파일에서 해당 줄만 바꾼다(예: `sed -i '' 's|^DB_NAME=.*|DB_NAME=mindrim|' <파일>`).
- `OPENAI_MODEL`은 엔터로 기본값(`gpt-6-luna`)을 쓴다.
- `MONGO_URI`는 컨테이너 안에서 본 주소다. 컨테이너 안의 `localhost`는 컨테이너 자신이라 서버의 DB를 가리키지 않는다.
  - 서버 호스트의 DB(현재 구성): `mongodb://host.docker.internal:8063`. 리눅스에서는 실행 시 `--add-host=host.docker.internal:host-gateway`가 필요하다(3.5).
    서버에서 `ss -ltn | grep 8063`이 `0.0.0.0:8063`이어야 이 방식이 된다. `127.0.0.1:8063`만 보이면 `--network host`와 `mongodb://127.0.0.1:8063`을 쓴다.
  - Mac Docker에서 Mac의 DB: `mongodb://host.docker.internal:27017` (옵션 없이 된다)
- `DB_NAME`은 0절의 표를 따른다. 별도 데모 DB가 필요하면 새 이름(예: `mindrium_demo`)을 쓰고, 그때만 3.4의 시드를 한다.

### 3.2 키와 모델 권한 점검

```bash
tools/deploy/check_openai_key.sh ~/secrets/mindrium-demo.env
```

| 결과 | 뜻 | 조치 |
|---|---|---|
| 둘 다 OK | 키 유효, 상담 모델 사용 가능 | 다음 단계 |
| 401 | 키가 틀렸거나 폐기됨 | 키를 다시 복사 |
| 403/404 (모델 줄) | 이 프로젝트에 모델 권한이 없거나 이름이 틀림 | OpenAI 프로젝트의 모델 권한 확인, 또는 env의 `OPENAI_MODEL` 변경 |
| 429 | 한도 초과 | 결제·사용 한도 확인 |

모델 이름을 바꾸면 응답 품질이 달라질 수 있다. 바꿨다면 5절의 확인을 모델 이름까지 같은 조건으로 다시 한다.
`gpt-6-luna`가 아닌 모델에서는 백엔드가 보내는 `reasoning_effort` 옵션이 빠진다(`counseling_respond.py`).

### 3.3 로컬 Docker에서 같은 이미지로 먼저 확인

```bash
docker build -t mindrium-backend:$(git rev-parse --short HEAD) backend/app
docker run --rm --name mindrium-local --env-file ~/secrets/mindrium-demo.env \
  -p 127.0.0.1:8090:8070 mindrium-backend:$(git rev-parse --short HEAD)
```

이미지에는 `backend/app/.env`가 들어가지 않는다(`.dockerignore`가 `.env`, `.env.*`를 제외). 그래서 이 컨테이너가 **배포용 키만** 쓰는지 확인된다.
이 단계는 선택이다. env 파일의 `MONGO_URI`가 서버 기준(`host.docker.internal:8063`)이면 Mac에서는 연결되지 않으므로,
로컬에서 확인할 때는 로컬 DB를 가리키는 별도 env 파일(예: `DB_NAME=mindrium_demo`)을 쓰고 3.4로 데모 계정을 만든다.

### 3.4 데모 계정과 점검

**새로 만든 데모 전용 DB일 때만** 시드한다. 시드 스크립트는 데모 계정의 기록을 지우고 합성 데이터로 다시 채운다.
기존 DB(`mindrim`)를 쓰면 이 단계 대신 그 DB에 있는 계정으로 로그인한다.
AI 상담(B 경로)은 허용 목록(`internal_account_allowlist.dart`)에 있는 이메일에서만 켜진다.

```bash
cd backend/app
MONGO_URI=<위와 같은 주소> DB_NAME=mindrium_demo DEMO_PASSWORD='<데모 비밀번호>' \
  python3 ../scripts/seed_demo_account.py

# 저장소 루트에서
BASE=http://127.0.0.1:8090 DEMO_PASSWORD='<데모 비밀번호>' tools/demo/preflight.sh
```

`preflight.sh`는 마지막에 `/counseling/respond`를 한 번 호출해 `prompt_version == respond_v16`를 확인한다. 키가 틀리면 여기서 실패한다.
시드 스크립트를 다시 돌리면 데모 계정 기록이 초기화된다.

### 3.5 외부 서버에 올리기

서버 CPU는 `ssh <서버> uname -m`으로 확인한다. `x86_64`면 `linux/amd64`, `aarch64`면 `linux/arm64`로 빌드한다.
Apple Silicon Mac에서 `--platform` 없이 빌드한 이미지는 x86 서버에서 돌지 않는다.

```bash
# 내 Mac에서
docker build --platform linux/amd64 -t mindrium-backend:<태그> backend/app
docker save mindrium-backend:<태그> | ssh <서버> docker load      # 또는 레지스트리 push/pull
ssh <서버> "mkdir -p ~/mindrium"
scp ~/secrets/mindrium-demo.env <서버>:~/mindrium/.env && ssh <서버> "chmod 600 ~/mindrium/.env"

# 서버에서
docker run -d --name mindrium-demo-backend --restart unless-stopped \
  --add-host=host.docker.internal:host-gateway \
  --env-file ~/mindrium/.env -p 8072:8070 mindrium-backend:<태그>
sleep 5 && curl http://localhost:8072/health
```

- `<서버>`는 `계정@115.145.134.180` 형식이다. sudo 없이 되도록 env 파일은 계정 홈(`~/mindrium`)에 둔다.
- 먼저 `docker ps`로 쓰고 있는 이름과 포트를 본다. 8070과 `mindrium-backend`는 기존 서비스라 데모는 `mindrium-demo-backend`와 8072를 쓴다.
  `container name ... is already in use` 오류가 나면 그 컨테이너를 지우지 말고 정체부터 확인한다(`docker ps -a --filter name=<이름>`).
- `-p 8072:8070`의 왼쪽은 외부에 열린 서버 포트, 오른쪽은 컨테이너 안 포트(고정)다. 8072는 방화벽에서 열려 있다.
- 시작 직후의 `curl: (56) Connection reset by peer`는 서버가 아직 뜨는 중이라는 뜻이다. 몇 초 뒤 다시 확인한다.

env 파일을 고친 뒤에는 컨테이너를 다시 만든다(4절과 같은 방식, `docker restart`는 env를 다시 읽지 않는다).

DB 연결은 없는 계정으로 로그인해서 빠르게 확인할 수 있다. 바로 `401 Invalid credentials`가 오면 DB 조회가 된 것이고, 몇 초 뒤 500이 오면 DB 연결 실패다.

```bash
curl -s -X POST http://115.145.134.180:8072/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"nobody@example.com","password":"x"}'
```

그 뒤 서버 주소로 같은 점검을 한다.

```bash
BASE=http://<서버>:<포트> DEMO_PASSWORD='<데모 비밀번호>' tools/demo/preflight.sh
```

단, `preflight.sh`의 기기(adb) 항목은 USB·무선 디버깅 기기가 없으면 실패로 표시된다. 서버 점검 목적이면 그 항목은 무시해도 된다.

### 3.6 안드로이드 앱 빌드와 설치

앱의 기본 API 주소가 이미 `http://115.145.134.180:8072`라서 서버 주소를 따로 바꿀 필요가 없다.
릴리스 빌드에서 HTTP는 이 호스트·포트만 허용된다(`api_client.dart`의 `_allowedCleartextApiHost/Port`, `network_security_config.xml`). 서버 포트를 바꾸면 이 두 곳도 함께 바꾼다.

```bash
flutter build apk --release \
  --dart-define-from-file=dart_defines/kakao.api.json \
  --dart-define=API_BASE_URL=http://115.145.134.180:8072
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

- `adb: command not found`: `~/Library/Android/sdk/platform-tools`를 PATH에 넣는다.
  `echo 'export PATH="$PATH:$HOME/Library/Android/sdk/platform-tools"' >> ~/.zshrc`
- 무선 디버깅: 폰과 Mac이 같은 Wi-Fi에 있어야 한다. 폰의 "페어링 코드로 기기 페어링" 창에 나온 IP:포트로 `adb pair`, 그다음 무선 디버깅 메인 화면의 (다른) IP:포트로 `adb connect`를 한다.
- `INSTALL_FAILED_UPDATE_INCOMPATIBLE`: 폰의 기존 앱이 다른 서명 키로 만들어졌다. 기존 앱을 지운 뒤 설치한다(폰에 저장된 로그인 정보는 사라지고, 서버 기록은 남는다).

## 4. 키를 교체해야 할 때 (유출 의심, 만료)

1. OpenAI 대시보드에서 **먼저 해당 키를 폐기**한다.
2. 새 키를 발급해 env 파일의 `OPENAI_API_KEY`만 바꾼다.
3. `tools/deploy/check_openai_key.sh`로 확인한다.
4. **컨테이너를 다시 만든다.** `docker restart`는 env 파일을 다시 읽지 않는다.
   ```bash
   docker stop mindrium-demo-backend && docker rm mindrium-demo-backend
   docker run -d --name mindrium-demo-backend --restart unless-stopped \
     --add-host=host.docker.internal:host-gateway \
     --env-file ~/mindrium/.env -p 8072:8070 mindrium-backend:<태그>
   ```
5. `tools/demo/preflight.sh`로 `respond_v16` 응답을 확인한다.

## 5. 배포 후 통과 기준

- [ ] `preflight.sh`가 `상담 모델 응답 (respond_v16, OpenAI 키 정상)`을 낸다
- [ ] 앱에서 상담 5턴 이상. `LLM_LED` 로그 그룹이 대부분 `direct`이고 `transport_fallback`이 없다
- [ ] 서버 로그에 `OPENAI_API_KEY not configured`, `counseling_respond: fail reason=http_401`, `http_429`가 없다
- [ ] 서버 DB(`mindrim`)에 새 상담 요약이 저장된다
- [ ] 컨테이너를 다시 만든 뒤에도 상담 기록과 이전 상담 회상이 유지된다
- [ ] 모바일 데이터(Wi-Fi 끔)로 로그인과 상담이 된다

`/health`는 `{"status":"ok"}`만 반환하고 DB와 OpenAI 연결은 확인하지 않는다. 위 항목을 직접 해봐야 정상이다.

## 6. 저장소에 과거 키가 남아 있는지

과거에 `lib/chatbot/chatbot_main.dart`에 OpenAI 키(`sk-proj-...`)가 직접 적힌 로컬 커밋이 두 군데 있었다(2025-11, 2025-12). 둘 다 원격에는 올라간 적이 없다.
2026-11-14에 로컬 git에서 키가 든 커밋과 객체를 제거했고, 모든 객체에서 `sk-proj-` 패턴이 나오지 않는 것을 확인했다.

- 그 키들은 OpenAI 대시보드에서 폐기된 것으로 안다. 폐기를 다시 확인하고 싶으면 대시보드의 오래된 키 목록을 본다.
- 이 저장소를 복사해 둔 다른 PC나 백업에는 옛 기록이 남아 있을 수 있다. 키가 폐기됐다면 문제가 없다.
- 새로 만드는 키는 코드에 직접 적지 않는다. 이 문서의 방식(env 파일)만 쓴다.
- 커밋 전에 `git diff --cached | grep -n 'sk-'`처럼 키 패턴을 한 번 훑어 보면 실수를 막을 수 있다.
