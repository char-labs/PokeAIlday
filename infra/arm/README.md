# 로컬 ARM 서버

ARM64 Docker Engine 28 이상, Compose, JDK 25를 사용한다. 프로젝트 루트에서 실행한다. 웹 빌드는 필요 없다. 실제 OAuth 설정이 없어도 API와 DB를 점검할 수 있다.

```sh
./services/api/gradlew -p services/api bootJar
cd infra/arm
if [ ! -e .env ]; then
  (umask 077; printf 'ARM_DB_PASSWORD=%s\nARM_BATTLE_KEY=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -base64 32)" > .env)
fi
docker compose up -d
curl --retry 30 --retry-all-errors --retry-delay 2 -fsS http://127.0.0.1:18089/actuator/health/readiness
```

- 개발 전용 `compose.override.yaml`이 API만 루프백에 연결한다. DB 포트는 열지 않는다. 부트 JAR 교체 후 `docker compose up -d --force-recreate api`를 실행한다. 종료는 `docker compose down`으로 하고 영구 볼륨을 보존한다.
- `.env`는 Git에서 제외한다. 기존 DB가 있는 경우 암호와 경기 키를 재생성하지 않는다. 제공자별 HTTPS 테스트에는 `ARM_GITHUB_CLIENT_ID`, `ARM_GITHUB_CLIENT_SECRET`, `ARM_GITHUB_CALLBACK_URL` 및 같은 형식의 `ARM_GOOGLE_*` 설정이 필요하다. README 게시용 GitHub App 인증과 구분한다.
- 웹 계정 기능은 같은 출처의 HTTPS와 등록한 콜백 경로 `/v1/auth/github/callback`과 `/v1/auth/google/callback`을 확보한 뒤 웹 빌드 설정과 서버 환경을 함께 켠다. 로컬 HTTP에는 실제 자격 증명을 넣지 않는다.
- 운영 전 DB 백업과 배포 키를 별도 보안 저장소에 보관한다. 복구 검증은 새 DB에서 수행하고 실행 중인 원본을 덮어쓰지 않는다. 단일 VM은 고가용성을 제공하지 않는다.

## 격리 검증

저장소 루트에서 동일한 JAR로 실행한다. 검증마다 새 Compose 프로젝트와 별도 임시 DB, 합성 기기 세션, 임의의 로컬 포트를 사용하고 완료 시 그 프로젝트의 볼륨만 제거한다. 운영 계정, 실제 세이브, GitHub 인증 정보는 사용하지 않는다.

```sh
python3 -B infra/arm/verify.py
(cd apps/macos && tuist generate --no-open)
python3 -B infra/arm/verify-macos.py
```

첫 검사는 약 100KB 크기의 합성 JSON으로 동기화 요청을 측정하고 오래된 버전 거절, API 중단·재시작, PostgreSQL 전체 백업을 별도 DB에 복원한 뒤 사용자별 저장 버전과 데이터 해시를 비교한다. 부하용 저장본은 실제로 플레이할 수 있는 파일이 아니다. 두 번째 검사는 Mac의 실제 앱 모듈과 테스트 전용 세션으로 대전·교환을 실행한다. 교환은 이 격리 환경에서만 자동으로 활성화된다.

## 기능 설정

- 일반 빌드는 별도 주소를 요구하지 않는다. Debug 실행 시 `POKEAILDAY_API_URL=http://127.0.0.1:18089`를 주면 메뉴 막대의 계정 화면이 표시된다. 실제 OAuth에는 별도의 HTTPS 환경이 필요하다. 실사용 주소는 앱 빌드 설정 `POKEAILDAY_CLOUD_ORIGIN`으로 전달한다.
- 기본 웹은 정적 편집기를 제공한다. 웹 계정 기능은 `NEXT_PUBLIC_CLOUD_ENABLED=1 make web-build`와 `ARM_WEB_LOGIN=true`를 함께 사용한다. 로그인 후 받은 GitHub 저장소 쓰기 권한을 웹에서 공유하지 않는다.
- 온라인 교환은 별도 설정 `ARM_TRADE_ENABLED=true`로 켠다. 설정을 끄면 신규 제안뿐 아니라 조회·확정도 멈춘다. 종료 전 진행 중인 거래를 확인한다. 근거리 교환과 세이브 동기화는 이 설정을 읽지 않는다.
- 이 구성에는 별도의 관리형 캐시나 문서 DB가 없다. 실제 부하에서 병목이 확인되면 [서버 기술 결정](../../docs/adr/0001-server-platform.md)을 재검토한다.

[단일 ARM VM의 HTTPS 설정과 별도 장치 백업](HOST.md)은 로컬 개발 설정과 분리한다.

### 인증 검사

`python3 -B infra/arm/verify-oauth.py`는 OpenSSL, JDK의 keytool, 로컬 `python:3.12-alpine` 이미지가 필요하다. 임시 Docker 내부망에서만 실제 API가 모의 HTTPS 공급자를 사용한다. Mac과 웹 한·영 콜백, 일회용 코드, 기기 구분, 브라우저 권한, 로그아웃을 검사한다. Google 토큰 서명과 대상·nonce, S256 검증, 계정 연결 충돌도 확인한다. 실제 Google·GitHub의 사용자 동의 화면과 운영 자격 증명은 검증하지 않는다.

`python3 -B infra/arm/verify-https.py`로 일회용 인증서와 루프백 포트로 운영용 Nginx HTTPS 구성, API·DB 비공개, 경로 제한과 세션 검증을 검사한다. 공개 DNS와 외부 인증서 발급은 이 검사에서 제외한다.
