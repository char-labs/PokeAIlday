# ARM VM 배포 준비와 복원

이 절차는 외부 배포를 승인받고 실제 계정과 도메인이 준비된 뒤 사용한다. [로컬 실행](README.md)은 기존 루프백 설정을 유지한다.

## 무료 자원 확인

[Oracle의 Always Free 기준](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm)에 따라 홈 리전에서 기존 자원의 합산 사용량을 먼저 확인한다. 2026-12-23 확인한 A1 무료 월 한도는 1,500 OCPU 시간과 9,000 GB 시간이다. 다른 사용량이 없을 때 VM.Standard.A1.Flex 한 대에 2 OCPU, 12 GB를 배정하면 31일 기준 각각 1,488시간과 8,928 GB 시간이다. 부트 볼륨을 포함한 블록 볼륨은 200 GB 한도에서 시작 용량을 50 GB로 잡는다. 백업과 전송량은 별도 확인한다.

- 콘솔에서 금액과 무료 대상 여부를 확인할 수 없거나 용량 부족이면 생성하지 않는다. 유료 전환이나 다른 리전 사용으로 우회하지 않는다.
- ARM64 Linux와 Docker Engine 28 이상, Docker Compose v2 이상을 사용한다. [Docker의 포트 공개 기준](https://docs.docker.com/engine/network/port-publishing/)에 따라 Nginx만 `127.0.0.1:443`에 연결한다. VM 방화벽에서 외부 80·443·8080·5432를 열지 않는다. SSH는 관리 장치에서만 허용한다.

## 운영 연결

Mac → 사설 HTTPS 주소 → Nginx → Spring Boot → PostgreSQL 순서로 요청을 처리한다. 웹 호스팅과 독립적이다. API와 DB는 호스트에 포트를 열지 않는다. Nginx는 API와 별도 네트워크를 공유하고 DB 네트워크에는 참여하지 않는다.

- 기본 설정은 VM 내부에서만 접근할 수 있다. 다른 Mac에서 사용하려면 관리 대상 기기에 한정한 VPN 또는 사설 터널로 루프백 HTTPS 주소까지 연결하고, 해당 기기의 DNS와 인증서 이름을 맞춘다. 이 구성만으로 외부 사용자의 Mac에 접속 권한이 생기지 않는다.
- Mac의 `POKEAILDAY_CLOUD_ORIGIN`은 경로 없는 `https://<API 호스트>`로 설정한다. [GitHub OAuth App](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/creating-an-oauth-app)에 `https://<API 호스트>/v1/auth/github/callback`을 등록한다. Google 웹 OAuth 클라이언트에는 `https://<API 호스트>/v1/auth/google/callback`을 등록한다. 로그인 브라우저도 해당 호스트에 접속할 수 있어야 한다. README 게시용 GitHub App과 분리한다.
- 시도 등록·로그인 시작·콜백·일회용 코드 교환에는 요청 빈도 제한을 둔다. 그 외 Mac 기능은 허용 경로와 Bearer 인증을 모두 요구하며 세션 검증은 API가 수행한다. 관리 경로, 일반 상태 조회, 이전 게임 API와 웹 대시보드 전용 경로는 전달하지 않는다. 인증된 사용자가 별도 클라이언트로 호출하는 것까지 차단하지는 않는다.
- 기존 정적 웹은 독립적으로 배포하며 API를 중계하지 않는다. 웹 편집기와 미리보기는 로그인 없이 사용할 수 있다. 이 운영 설정에서는 독립적인 대시보드 로그인을 끈다. Mac에서 시작한 인증은 웹 빌드에 `NEXT_PUBLIC_API_ORIGIN=https://<API 호스트>`를 지정하면 사용할 수 있다. `pokeailday.com/login/`과 `/en/login/`은 제공자를 선택한 뒤 브라우저를 해당 HTTPS API로 이동시킨다. 이 과정에 Vercel의 API 전달이나 웹 세션 공유는 필요하지 않다. 로그인 페이지 자체는 웹 호스팅이 필요하다.

## 배포 준비

저장소 루트에서 다음 명령으로 JAR, Nginx 템플릿과 운영 구성만 묶는다. 웹 빌드와 로컬 포트 설정, 인증서와 비밀 파일은 포함하지 않는다.

```sh
./services/api/gradlew -p services/api bootJar
sh infra/arm/package-host.sh "$HOME/pokeailday-host.tar.gz"
```

서버의 새 릴리스 디렉터리에 압축을 풀기 전 출력한 SHA-256을 대조한다. 서버에만 있는 `/etc/pokeailday/host.env`는 배포 계정 소유, 권한 0600으로 둔다.

- `ARM_API_DOMAIN`에는 경로와 포트 없는 API DNS 이름을 지정한다. `ARM_TLS_DIR`은 인증서 체인 `fullchain.pem`과 개인키 `privkey.pem`만 있는 절대 경로다. Nginx가 이 디렉터리를 읽기 전용으로 사용한다. 실제 도메인 인증서 발급·갱신은 별도 관리하고 교체 후 `sh infra/arm/host.sh reload`로 구성을 검사하고 다시 읽는다.
- `ARM_GITHUB_CLIENT_ID`, `ARM_GITHUB_CLIENT_SECRET`, `ARM_GOOGLE_CLIENT_ID`, `ARM_GOOGLE_CLIENT_SECRET`에 각 제공자의 등록 값을 넣는다. 두 콜백 주소는 `ARM_API_DOMAIN`으로 설정된다. 최초 설치 시 `ARM_DB_PASSWORD`는 `openssl rand -hex 32`, `ARM_BATTLE_KEY`는 `openssl rand -base64 32`로 각각 생성한다. 기존 DB를 복구할 때는 별도 보관한 기존 키를 사용한다. 교환은 검증이 끝나기 전까지 비활성으로 둔다.
- 릴리스 루트에서 `sh infra/arm/host.sh check`로 Compose 구성을 확인한다. 승인 후 `sh infra/arm/host.sh start`로 시작하고 `sh infra/arm/host.sh status`로 바인딩을 확인한다. 업데이트 전 별도 백업을 확인한다. 같은 프로젝트 이름을 유지해 DB 볼륨을 재사용한다.
- 운영 전 사설망에서 실제 인증서 검증, 미인증 저장 조회 401, 관리 경로 404, 테스트 계정 로그인·로그아웃을 확인한다. 외부망에서는 포트에 접속할 수 없어야 한다.

## 별도 Mac에 보관

백업은 사용자 저장과 인증 메타데이터가 포함된 평문 DB 덤프다. FileVault가 켜진 관리용 Mac에서 소유자 전용 디렉터리와 검증된 SSH 호스트 키를 사용한다. 서버의 전용 백업 공개키에는 `restrict,command="sh /opt/pokeailday/current/infra/arm/host.sh backup"`을 지정한다. 경로는 실제 활성 릴리스에 맞춘다. 일반 SSH 셸 키와 분리한다. Mac의 SSH 설정에 전용 키를 사용하는 별칭 `pokeailday-backup`을 지정한다.

```sh
python3 -B infra/arm/backup.py "$HOME/Private/PokeAIlday" --ssh-host pokeailday-backup
```

수동 백업과 복원을 확인한 뒤 매일 현지 시각 03시 15분에 실행할 LaunchAgent를 생성할 수 있다. 아래 명령은 설정 파일만 만들며 실행 등록은 하지 않는다. 스크립트 경로를 이동하면 다시 생성한다.

```sh
job_dir=$(mktemp -d)
python3 -B infra/arm/backup-schedule.py > "$job_dir/com.pokeailday.backup.plist"
plutil -lint "$job_dir/com.pokeailday.backup.plist"
```

승인된 관리용 Mac의 사용자 LaunchAgents 디렉터리에 검토한 파일을 설치하고 로그인 세션에서 등록한다. Docker와 SSH가 작동하는 환경에서 실행하고 마지막 성공 시각과 여유 공간을 감시한다. SSH 옵션을 생략하면 로컬 개발 DB가 대상이다. 스크립트는 덤프 전체를 PostgreSQL 18 도구로 읽을 수 있을 때만 0600 파일로 확정한다. 전송 실패 시 기존 백업은 유지된다. 기존 파일은 자동 삭제하지 않는다. 운영 전 보존 기간과 삭제 담당자를 정한다.

정기적으로 별도 격리 DB에 `pg_restore -e`로 복원해 계정 수, 저장 버전과 해시를 비교한다. 탈퇴 후 남은 백업이 계정이나 세션을 되살리지 않도록 실서비스 연결 전에 삭제 내역을 반영하고 세션을 폐기한다. `python3 -B infra/arm/verify.py`는 임시 DB에서만 합성 저장본으로 이중 저장과 복원 일치를 검사한다.
