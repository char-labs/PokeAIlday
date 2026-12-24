# macOS 상태·표시·자원 수명

## 선택형 계정과 독립 실행 (2026-12-24)

[책임 명세](../specs/2026-11-09-client-server-responsibilities.md)와 [선택형 온라인 기능](../specs/2026-12-23-offline-first-services.md)을 따른다. 기본 빌드는 서버 주소가 없어도 시작한다. 메뉴 막대와 설정에서 **로그인 및 클라우드 저장**을 연다. `POKEAILDAY_CLOUD_ORIGIN`으로 HTTPS 출처를 지정하면 Google·GitHub 로그인을 시작할 수 있다. 미설정 빌드에서는 로컬 플레이 안내를 표시한다. Debug 빌드에서는 `POKEAILDAY_API_URL`로 출처를 바꿀 수 있고 루프백 HTTP도 허용한다.

`CloudAccount`는 `TokenUsageStore`의 변경을 구독한다. 계정에 연결해도 `onlineSession`은 비워 두고 기존 로컬 저장과 게임 명령을 그대로 사용한다. 서버 오류·타임아웃·세션 만료가 성장, 조우, 배틀, 로컬 저장/복원, 근처 대전과 교환을 차단하지 않는다. GitHub 프로필 펫도 별도 인증으로 GitHub에 직접 연결한다.

- 로그인과 이 Mac의 동기화 동의를 구분한다. 클라우드 세션은 앱 번들·출처별 키체인에 두며 동의와 마지막 동기화 기준은 계정별로 구분한다.
- 동의 후 시작·잠자기 해제·5분 주기 및 파티 구성, 대표 종, 포획 종 수, 전투 진입/종료 등의 변화에 동기화를 시도한다. 로컬 저장이나 전투·거래가 진행 중이면 적용을 보류한다. 실패해도 다음 시도는 정상 저장된 로컬 진행을 기준으로 한다.
- `CloudSnapshot`은 허용한 게임 필드만 추린다. 복원할 때는 이 Mac의 토큰 기준점과 근처 대전 기록 등을 유지한다. 서버 전송에 로컬 봉인 파일, 원본 로그, 대화, 인증 정보와 분석 기록을 사용하지 않는다.
- 저장본이 충돌하면 두 개를 각각 봉인해 백업한 후 하나를 고른다. 결정 시점에 게임 상태와 서버 버전을 다시 검사하고 두 백업을 복호화해 대조한다. 백업이 없거나 손상됐으면 두 파일을 다시 만들고 사용자에게 다시 선택을 요청한다. 백업이나 복원 검증이 실패하면 원본을 유지한다. 선택하지 않은 진행을 합산하지 않는다.
- 온라인 대전·교환은 서버의 확정 결과를 기다린다. 온라인 교환은 기본 비활성이다. 웹 대시보드와 로그아웃·회원탈퇴의 동작 및 출시 전 결정 사항은 [서버 계약](server-and-sync.md)에 기록한다.

## 기존 서버 경로와 로컬 저장 (v0.1.0부터)

온라인 경로(계정·동기화·서버 배틀·PvP·활동 outbox)는 `OnlineGameSession`에
보존하되 아무도 만들지 않으므로 `TokenUsageStore.onlineSession`은 항상 nil이고 `isLocalOnly`는 그 판정이다.
`GameSyncClient`도 세션 안에서만 만든다. 이 경로의 OAuth, outbox, 공유 활동, PvP polling,
서버 정책 다운로드와 자동 업데이트 API도 실행하지 않는다. 계정 화면 대신 설정을 표시한다.
두 경로가 있는 Store 메서드는 세션이 있으면 먼저 넘기고 로컬 본문만 남긴다. 화면은 온라인 상태를
`TokenUsageViewState.online`(`OnlineViewState`)으로 읽고 `store.online == nil`로 로컬을 판정한다.

별도 `Application Support/PokeAIlday/local-v1/game.json`을 사용한다. 기존 UserDefaults의
`trainer-game`, 레거시 세션 키체인, outbox와 기존 서버 저장은 읽거나 변경하지 않는다. 개발/QA 번들 ID는
별도 폴더를 쓴다. `LocalGameSaveStore`는 버전 검증, 원자적 쓰기와 직전 정상본 백업을 맡는다.
세이브와 백업은 `LocalSaveCipher`로 봉인하고, 읽을 때 합법성 검사(아이템 종류별 최대 99개 등)를 거친다.
상세 설계와 키 운영 문서는 저장소 밖에서 관리한다.
제품 분석은 `AnalyticsRecorder` 경계 뒤에 있다. 시작 시 세이브에 분석 프로필을 저장하고, 로컬 저장이 성공한 뒤에만 이벤트를 Mixpanel SDK 큐(`~/Library/Caches/compokeaildaymacosanalytics_MPDB.sqlite`. SDK가 번들 ID 기반 instance 이름의 점을 뺀다)에 넣는다. Debug 빌드는 `POKEAILDAY_MIXPANEL_SERVER_URL`로 전송 주소를 바꿀 수 있다([전송 검증](../qa/2026-11-11-analytics-delivery.md)). 화면 표시 이벤트는 `PetView`가 `TokenUsageViewState.recordDisplay(_:)`로 보고하고, 최초 1회 표시는 세이브의 표시 마커를 저장으로 소비한 뒤에 기록한다. 프로젝트 토큰이 없는 빌드는 아무것도 보내지 않는다. 토큰 주입과 결정은 [지표 계측 계획](../plans/2026-11-11-product-value-metrics-instrumentation.md)을 따른다.

GitHub 프로필 펫은 서버 없이 앱이 GitHub API를 직접 부른다. 사용자가 펫 메뉴에서 기기 코드로 연결한 뒤에만, 첫 파티 슬롯의 GIF(`pokeailday-pet.gif`)와 README 블록을 `<아이디>/<아이디>` 저장소에 쓴다. 보내는 것은 펫 그림, 종 이름, 레벨, 이로치 여부와 마지막으로 연결한 Mac을 구분하는 임의 ID뿐이며 세이브·토큰 사용 기록·대화는 보내지 않는다. 토큰은 키체인 `github-profile-pet-tokens`에 두고, GitHub App Client ID는 Git 제외 xcconfig(`POKEAILDAY_GITHUB_APP_CLIENT_ID`)로 넣는다. Client ID가 빈 빌드는 네트워크 요청을 하지 않고 **GIF로 저장**만 연다([명세](../specs/2026-12-21-github-readme-pet-gif.md)).
명령은 게임 복사본에 적용하고 저장 성공 후 UI에 발행한다. 실패 시 원본 상태를 유지한다.

CLI 토큰·데스크톱 활동 적립, 야생 조우의 최초 표시 기록, 야생 배틀 시작은 저장본 인코딩·검증·암호화와 직전 정상본 검증을 백그라운드에서 수행한다. 새 본문과 백업은 같은 볼륨의 임시 디렉터리에 쓴다. 메인 스레드에서는 게임 상태 버전을 확인하고 백업과 본문을 원자적으로 차례로 교체한 뒤 상태를 공개한다. 준비 중 파티 변경·교환 등 다른 저장이 먼저 끝나면 예전 결과를 폐기한다. 활동은 남겨 둔 누적값으로 다시 처리하며 배틀 시작은 같은 조우에 한해 재시도한다. 앱 종료나 업데이트를 요청하면 진행 중인 로컬 저장이 끝날 때까지 기다린다.

백업 내보내기/불러오기를 제공한다. 복원은 확인 후 적용하고 이전 원본을
`before-restore-<UUID>` 파일로 보존한다. 내보내기는 봉인된 `.pokeaildaysave`이며 평문 백업은 복원하지 않는다.
손상되거나 인증에 실패한 저장본은 정상 백업으로 복구하지만
미지원 버전/온라인 저장을 자동 변환하지 않는다. CLI 기준점은 가져온 Mac의 값을 재사용하지 않는다.

[승인 명세](../archive/specs/2026-11-06-local-single-player-v010.md),
[로컬 규칙과 범위](../domain/local-single-player.md)를 따른다.

## 책임

- `PetView`는 펫·패널 탐색과 표시 연출을 조합한다. 표시 계약은
  `TokenUsageViewState`, 계정과 회복 대상 UI는 `AccountPanel`과 `RecoveryItemPanel`에 있다.
  계정 패널 상태와 회복 대상 선택은 부모의 binding으로 유지해 화면 재진입 시 초기화하지 않는다.
  `PetView.swift`에는 상태·`body`·목적지 이동만 두고, 화면 영역별 코드는 `PetView+DesktopPet`, `+Status`,
  `+Party`, `+Keyboard`, `+BattleInput`, `+BattlePlayback`, `+BattleContent`, `+Panels`, `+Evolution` 확장에 둔다.
- `TokenUsageStore`는 게임 상태, 서버 명령, 활동 outbox 및 알림의 순서를 조정한다.
  파일 스캔은 `TokenUsageTracking.TokenUsageScan`에 소유권을 맡긴다.
  Store는 `@Observable`이라 뷰는 자기가 읽는 값이 바뀔 때만 다시 그려진다. 앱의 로그인 항목·펫 크기는
  `gameChanges`(현재 게임과 이후 변경)를 구독한다. 책임별 코드는 `TokenUsageStore+LocalSave`, `+Analytics`,
  `+GameCommand`, `+Activity`, `+Notifications` 확장에 있고, 이전 서버 판정 경로는 `OnlineGameSession`에 있다. 새 계정 창은 `CloudAccountView`와 `CloudAccount`가 담당한다.
- `TrainerGame`은 게임 aggregate다. 개체·기술·야생 조우·전투·학습 값과 코덱은
  `GamePokemon`, `GameMove`, `WildEncounter`, `BattleState`, `MoveLearningState` 파일에 있다.
  로컬 필드/전투 도구 사용은 같은 회복 효과를 재사용하고 전투의 상대 턴은 기존 경로에서 실행한다.
  `TrainerGame.swift`에는 저장 상태·성장·파티 규칙을 두고, 코덱·도구·로컬 조우·로컬 배틀 명령·턴·PC 보관함은
  `TrainerGame+Codec`, `+Items`, `+LocalEncounter`, `+LocalBattleCommand`, `+LocalBattleTurn`, `+Storage`에 있다.
  게임 명령은 `GameCommand` enum으로 주고받는다(`performLocalCommand`, Store의 `performGameCommand`). 분석 값·DEBUG 로그·서버 요청은 `GameCommand.name`과 서버 필드로 이전 문자열을 그대로 쓴다.
  조우 게이지 계산은 `EncounterGauge`가 맡는다. 세이브 호환은 `SaveCompatibilityTests`의 골든 fixture가 고정한다.
- `GameSyncClient`는 인증·동기화와 명령의 순서를 유지한다. DTO, JSON 값, 키체인 접근은
  `GameSyncPayloads`, `JSONValue`, `Keychain`으로 분리한다. HTTP 응답 처리는 공유하지만
  optional GET의 404/204와 일반 요청의 필수 응답, 계정 삭제/로그아웃의 401 처리는 구분한다.
  저장 상태 JSON은 기존 JSON 값에서 직접 인코딩하여 중간 `Any` 객체 트리를 추가 생성하지 않는다.

## 로그 스캔

Claude 세션 상태 파일은 macOS 프로세스 ID로 표현할 수 있는 양수만 조회한다. 잘못된 ID는 해당 세션에서만 건너뛴다.

약 2초 갱신마다 새 blocking read를 무조건 만들지 않는다. 스캔 중 요청은 건너뛰고
완료 후 다음 갱신을 허용한다. 스캔은 main actor 밖에서 수행하며 reader의 기존 offset,
중복 제거·활동 기준점을 유지한다. epoch 입력은 스캔 요청 시점의 값이다.

취소 시 진행 중인 파일 읽기 자체를 중단한다고 보장하지 않는다. 읽기가 실제로 끝날 때까지
작업 소유권을 유지하고 취소된 결과는 store에 전달하지 않는다. 업데이트 준비 시 취소하며
store 해제 시 갱신/알림 Task, scan 해제 시 진행 중인 Task를 취소한다.
`DesktopActivityMonitor`도 해제 시 등록한 workspace observer를 제거한다.

리더는 64 KiB 청크로 읽고 누적 사용량 계산을 한 번 수행해 표시 합계·활동 집계에 재사용한다.
청크 안에서 끝나는 JSONL 행은 읽기 버퍼를 공유해 파싱한다. 청크 경계를 넘는 행만 이어 붙인다.
세션 활동 확인 시 폴더를 다시 탐색하지 않는 주기에는 파일 정보를 한 번 읽어 수정 시각과 변경 여부를 함께 확인한다.
큰 미완성 JSONL 한 줄은 다음 append를 처리하기 위해 여전히 보관한다. 유효한 사용량을
누락시키는 임의의 행 크기 제한은 없다. 따라서 한 줄 크기에 비례하는 임시 메모리 사용과
파일/메시지 ID 수에 비례하는 중복 제거 메타데이터까지 상수 크기로 제한한 것은 아니다.
원본 대화는 업로드하거나 추가 파일에 보관하지 않는다.

펫 춤을 정하는 작업 감지는 350ms마다 돈다. 트랜스크립트 폴더 전체 탐색은 3초에 한 번만 하고,
그 사이에는 이미 최근(11분 안에 수정)으로 확인된 트랜스크립트만 다시 확인한다. 그래서 진행 중인
세션의 시작·종료는 바로 반영되고, 새로 생긴 트랜스크립트나 오래 쉬던 트랜스크립트는 최대 3초 늦게 잡힌다.
트랜스크립트 폴더(`~/.claude/projects` 등)가 심볼릭 링크여도 링크된 폴더를 읽는다(2026-11-28).
읽는 폴더는 기본 위치(`~/.codex/sessions`, Orca `codex-runtime-home/home/sessions`, `~/.claude/projects`, 상태 파일 `~/.claude/sessions`와 Orca `claude-profiles/*/home/sessions`)에, 실행 중인 에이전트가 쓰는 위치를 더한 것이다. 3초마다 같은 사용자의 `claude`·`codex`(npm `node` 실행 포함, 네이티브 Claude는 버전 이름 실행 파일) 프로세스에서 `CODEX_HOME`·`CLAUDE_CONFIG_DIR`만 읽어 `<CODEX_HOME>/sessions`, `<CLAUDE_CONFIG_DIR>/projects`·`sessions`를 함께 읽는다. 찾은 폴더 경로는 앱 설정(`agentHomeFolders`)에 남겨 다음 실행에도 첫 스캔부터 읽고, 사라진 폴더는 불러올 때 뺀다. 몇 초 만에 끝나는 실행(`codex exec`)이 프로세스 확인 사이에 끝나도, 한 번 본 폴더라면 놓치지 않는다. 그래서 alias, Orca 계정·프로필, cmux 에이전트 프로필로 바꾼 폴더도 터미널 종류(Warp·tmux·Terminal 등)와 관계없이 추적한다. 다른 환경 변수는 읽은 즉시 버리고 저장·전송하지 않는다. 저장하는 것은 폴더 경로뿐이고 이 Mac에만 남는다. 실제 경로가 같은 폴더와 장치·inode가 같은 파일(Orca의 hardlink 미러)은 한 번만 읽는다. 첫 스캔 뒤 찾은 폴더의 지난 기록은 기준점으로만 쓴다. 원격(SSH)·WSL 에이전트는 이 Mac에 파일이 없어 추적하지 않는다([명세](../specs/2026-12-02-agent-home-discovery.md)).
Codex에서 아직 끝나지 않은 작업은 잠자기 중에도 마지막으로 읽은 위치를 기억한다. 복귀 후 같은 작업의 새 메시지나 도구 호출을 확인하면 춤과 이동을 재개한다. 사용자 응답을 기다리는 동안에는 대기 상태를 유지한다.

## 이미지

`SpriteAnimation`은 전투/관장 APNG 디코딩·프레임 지연·선택을 공유한다.
bundle과 리소스 경로로 키를 분리하고 원본 캔버스·방향별 fallback을 유지한다.
공통 `NSCache`는 16개·decoded bitmap 비용 8 MiB를 퇴출 기준으로 설정한다.
일반 펫 이미지에도 16개·8 MiB, 메뉴 아이콘에는 32개 기준을 사용한다.
이 값은 `NSCache`의 정책 힌트이며 OS가 보장하는 정확한 메모리 상한이 아니다.
캐시는 언제든 비워질 수 있고 다음 접근에서 리소스를 다시 읽는다.

일반 스프라이트는 잘라낸 프레임을 독립 CGContext bitmap으로 그린 뒤 보관한다.
같은 bitmap에서 불투명 픽셀 수를 계산해 기존 진화 표시 크기 계산을 유지한다.
RGB 원본의 색상 프로필도 유지해 반투명 픽셀의 색 변환을 피한다.
원본 PNG/APNG나 게임 상태를 변경하지 않는다.

## 검증 범위

회귀 테스트는 느린 스캔 중 재요청 10,000번, 취소 후 결과 차단/재시작,
8 MiB 미완성 행의 append·사용량 보존, 합성 시트의 프레임 크기·메뉴 이미지 재사용,
캐시 삭제 후 APNG 재로드·프레임 시간 및 관동 리소스 디코딩을 포함한다.
캐시 재로드 검증은 명시적 삭제 후의 복구를 검사하며 OS 메모리 압력 상황을 재현한 것은 아니다.
장시간 앱 실행의 RSS나 과거 메모리 급증 원인은 측정·확정하지 않았다.
누락된 이미지 경로의 negative cache는 이번 통합에 포함하지 않아 누락 시 리소스 조회가 반복될 수 있다.
현재 제공되는 151종 animated front 리소스에는 이 누락 경로가 적용되지 않는다.

관련 변경과 명령 결과는 [리팩토링 스펙](../archive/specs/2026-11-06-responsibility-and-memory-refactor.md)에 기록한다.

[전체 타임라인 입자·타이밍 검증](../qa/2026-11-09-hgss-frame-parity.md): SE 대기 시간의60→30Hz 단위 변환, 이동 방출기의 종료 순서, 곡선 시작 좌표, 회전 깊이·종료와 공중날기 초기 이동을 보정했다. 선정 장면의 모든 틱을 비교하며, 전체467개 기술의 픽셀 일치와 정확한 소리·울음 종료 시점은 여전히 검증 중이다.

후속 보정은 네이티브 태스크의 공용 인자 레지스터와 방출기 종료 대기를 반영했다. 고정 조건의 최신 대조에서는 기본 연출 467종과 두 번째 연출 분기 22종의 양쪽 화면이 비교 영역에서 일치했다. 유한 효과음과 관동 울음소리의 대기 시간에는 원본 엔진의 측정값을 사용한다. 다른 종과 난수 조건, 전투 전체 화면은 별도 검증 범위다. [2026-11-18 대조 기록](../qa/2026-11-09-hgss-frame-parity.md#2026-11-18-branch-and-battle-verification).
