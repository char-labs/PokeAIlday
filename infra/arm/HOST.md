# ARM VM 배포 준비와 복원

이 절차는 외부 배포를 승인받고 실제 계정과 도메인이 준비된 뒤 사용한다. [로컬 실행](README.md)은 기존 루프백 설정을 유지한다.

## 무료 자원 확인

[Oracle의 Always Free 기준](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm)에 따라 홈 리전에서 기존 자원의 합산 사용량을 먼저 확인한다. 2026-12-23 확인한 A1 무료 월 한도는 1,500 OCPU 시간과 9,000 GB 시간이다. 다른 사용량이 없을 때 VM.Standard.A1.Flex 한 대에 2 OCPU, 12 GB를 배정하면 31일 기준 각각 1,488시간과 8,928 GB 시간이다. 부트 볼륨을 포함한 블록 볼륨은 200 GB 한도에서 시작 용량을 50 GB로 잡는다. 백업과 전송량은 별도 확인한다.

- 콘솔에서 금액과 무료 대상 여부를 확인할 수 없거나 용량 부족이면 생성하지 않는다. 유료 전환이나 다른 리전 사용으로 우회하지 않는다.
- ARM64 Linux와 Docker Compose 2.24.4 이상을 사용한다. 방화벽에서 일반 요청은 TCP 80·443만, SSH는 관리 장치에서만 허용한다. PostgreSQL과 API 포트는 공개하지 않는다.
- 전용 DNS 호스트를 VM에 연결한다. [GitHub OAuth App](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/creating-an-oauth-app)에 홈페이지와 같은 출처의 `https://<호스트>/v1/auth/github/callback`을 등록한다. README 쓰기용 GitHub App과 분리한다. Mac 빌드의 `POKEAILDAY_CLOUD_ORIGIN`은 경로 없는 같은 HTTPS 출처다.

## 배포 준비

저장소 루트에서 아래 명령으로 계정 기능을 포함한 웹과 API를 묶는다. 로컬 웹 산출물은 마지막에 기본 설정으로 다시 만든다. 묶음에는 웹 공개 파일이 들어가므로 배포 권한과 내용을 따로 확인한다. 기존 로컬 프록시의 마운트가 바뀌었다면 해당 프록시만 다시 만든다.

```sh
./services/api/gradlew -p services/api bootJar
sh infra/arm/package-host.sh "$HOME/pokeailday-host.tar.gz"
make web-build
```

서버의 새 릴리스 디렉터리에 압축을 풀기 전 출력한 SHA-256을 대조한다. 서버에만 있는 `/etc/pokeailday/host.env`는 배포 계정 소유, 권한 0600으로 둔다. `ARM_DOMAIN`에 포트와 경로 없는 DNS 이름, `ARM_GITHUB_CLIENT_ID`와 `ARM_GITHUB_CLIENT_SECRET`에 등록한 값을 넣는다. 최초 설치 시 `ARM_DB_PASSWORD`는 `openssl rand -hex 32`, `ARM_BATTLE_KEY`는 `openssl rand -base64 32`로 각각 생성한다. 기존 DB를 복구할 때는 별도 보관한 기존 키를 사용한다. 교환은 검증이 끝나기 전까지 기본값인 비활성 상태를 유지한다.

- 릴리스 루트에서 `sh infra/arm/host.sh check`로 구성을 확인한다. 이 명령은 자격 증명의 진위나 실제 발급 가능한 인증서를 확인하지 않는다.
- 승인 후 `sh infra/arm/host.sh start`로 시작하고 `sh infra/arm/host.sh status`로 상태를 본다. 같은 프로젝트 이름을 유지해 DB와 인증서 볼륨을 재사용한다. 업데이트 전 별도 백업을 확인한다. DB 마이그레이션과 이전 버전의 호환성을 확인하기 전에는 이전 JAR로 되돌리지 않는다.
- `/v1/status`, 한국어·영어 페이지, 테스트 계정 로그인과 로그아웃을 실제 HTTPS에서 확인한다. 외부의 `/actuator/*`는 404여야 한다. 운영 장애 시 사용자 로컬 게임을 초기화하거나 백업본을 자동 업로드하지 않는다.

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
