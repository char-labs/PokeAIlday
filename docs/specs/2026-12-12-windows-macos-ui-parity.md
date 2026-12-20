# Change spec: Windows 앱 — macOS 앱 UI 전부 옮기기

Status: Approved
Owner: char-yb
Approval: 2026-12-12 사용자 결정. "지금 macOS 앱처럼 모든 UI가 그대로여야 해", 범위 질문에 "macOS 앱 UI 전부"를 골랐다. 같은 날 "펫 우클릭 시 UI는 윈도우 전용이라 어쩔 수 없지만, 단축키도 윈도우에 맞게 수정해야해", 우클릭 메뉴 질문에 "항목 맞추고 Ctrl로 표기"를 골랐다. 같은 날 초안과 P1~P6 제안에 "제안대로 진행해줘"로 승인했다(P6은 W7 전에 API를 정한다).
Current contract: [Windows 앱 1차 스펙](2026-12-06-windows-app.md), [ADR-0003](../adr/0003-windows-app-language.md), [성장·작업 반응](../domain/progression.md)
Related plan: [Windows macOS UI 이식 체크리스트](../plans/2026-12-12-windows-macos-ui-parity.md)

## Change and acceptance

1차 스펙은 게임 화면 전체를 non-goal로 두었다. 이 변경은 그 non-goal을 거두고, macOS 게임 패널과 펫 주변 UI를 Windows에서 같은 모양·같은 동작으로 보여 준다. 옮길 양은 macOS 화면 코드(`Domains/Pet/Presentation/Sources`) 약 34,000줄과 게임 규칙(`Domains/Pet/Domain/Sources`) 약 12,000줄이다(2026-12-12 측정).

공통 수용 기준:

1. 각 화면은 macOS 렌더와 픽셀로 대조한다. macOS 스냅샷(같은 상태, 같은 크기)과 Windows 렌더의 채널 차이 8 이하인 픽셀만 같다고 보고, 다른 픽셀 0개를 목표로 한다. 글자는 GDI 래스터라 차이가 남을 수 있으며, 그 화면의 QA에 남은 차이와 이유를 적는다. 첫 사례는 가방 그림이다(`briefcase.rs`의 `artwork_matches_the_macos_render`, 차이 0).
2. 문구는 macOS의 `localization-*.json`과 같은 ko/en 문장을 쓴다.
3. 키 입력은 macOS `GameKeyboard`와 같은 의미를 갖는다. macOS의 ⌘ 조합은 Windows에서 Ctrl 조합으로 바꾸고, 화면과 메뉴에 보이는 단축키 표기도 Ctrl로 바꾼다(아래 P5).
4. 펫 우클릭 메뉴는 Windows 기본 팝업 메뉴를 쓰고, 항목은 macOS와 같은 순서로 둔다: 펫 고정, 미니 펫, 이름 표시, 경험치 표시, 크게 (Ctrl++), 작게 (Ctrl+−), 종료. 단축키 표기는 Windows 관례대로 메뉴 오른쪽 열에 둔다.
   - 2026-12-20 macOS 포팅([펫 메뉴 찾기 스펙](2026-12-17-pet-menu-discoverability.md)): 트레이 메뉴가 macOS 메뉴 막대 메뉴처럼 게임 열기, 펫 보이기/숨기기(Windows 전용), 네 스위치(체크 표시), 크게·작게, 종료를 둔다. 포켓몬이 없으면 펫 항목은 흐리게 둔다. 메인 메뉴에 설정 앞 "펫" 칸을 더해 펫이 바탕화면처럼 그린 무대에 서고(고정을 끄면 무대를 걷고 가끔 뛴다), 네 스위치와 크기 슬라이더를 둔다. 처음 열기 전까지 "새로" 표시가 붙는다. 무대 걷기 타이머(33 ms)는 그 페이지가 고정 꺼짐·애니메이션 켜짐일 때만 돈다. 펫 크기는 25%마다 서로 다른 크기로 그리고 그림 원점을 화면 정수 픽셀에 맞춘다. 게임 패널을 가장자리로 끌면 놓은 크기가 그대로 남는다(macOS `82efa13f`). Windows는 패널 크기를 다음 실행에 남기지 않고 패널 확대 단축키도 없어, 드래그한 크기는 이번 실행 동안만 유지된다. 라운지 앞줄 빈 좌석 (8,11)·(10,11)·(11,11) 중 한 곳에 펫 메뉴를 알려 주는 소녀가 위를 보고 앉아 있다가 말을 걸면 돌아본다(macOS `c16bf9c0`).
   - 2026-12-21 macOS 누락분 포팅(2026-12-07~15 커밋 점검): 창 가장자리를 걸어 넘어가면 웅크렸다가 60° 포물선으로 18포인트 뛰어오른 뒤 바깥쪽으로 떨어진다(`763e5cba`, `walk.rs`). 작업 표시줄이나 디스플레이가 바뀌면(`WM_SETTINGCHANGE`의 `SPI_SETWORKAREA`, `WM_DISPLAYCHANGE`) 펫이 다시 선다(`d03a9474`). 만남 게이지가 찬 채 쿨다운만 남으면 쿨다운이 끝나는 순간 한 번만 도는 타이머(`TIMER_ENCOUNTER`)로 야생 포켓몬을 만든다(`9182a56d`). 메인 메뉴의 배지 칸은 "체육관", 보스 페이지가 보이면 "체육관·보스"로 부른다(`2cdc570e`). 회복 도구는 쓸 수 있는 첫 포켓몬에 커서를 둔다(`dd714ab2`, 필드). 라운지 인물 카드는 그림이 그려진 픽셀만 클릭을 받아 TV 앞 소년 뒤의 TV를 누를 수 있다(`f71e08fc`). 관장·트레이너는 기절 뒤 플레이어 포켓몬에 가장 유리한 후보를 내보낸다(`ccfd52de`).
   - 2026-12-21 macOS 누락분 포팅 2: 게임 패널이 열려 있을 때 Ctrl++(Ctrl+=·숫자패드 +)·Ctrl+−는 브라우저처럼 패널을 화면 픽셀 한 단계씩 확대·축소하고 Ctrl+0은 기본 크기로 돌린다(`6c8b2e63`, macOS `steppedZoom`). 왼쪽 위 모서리를 지키고 작업 영역 밖으로 나가면 안으로 당긴다. 한도에서는 바뀌지 않는다. 바탕화면 펫 크기는 우클릭·트레이·펫 페이지의 크게·작게로만 바꾸고, 메뉴 이름의 단축키 표기를 뺐다. 키보드 안내 줄은 "Ctrl + / − / 0 — 화면 확대 / 축소 / 원래 크기"다("Ctrl++ · Ctrl+− · Ctrl+0"은 동작 열을 침범한다). 가장자리 끌기는 지금처럼 비율을 지키고, 옆 가장자리를 끌어 높이가 작업 영역을 넘으면(위·아래는 너비) 패널을 안쪽으로 밀어 계속 키운다(`dca31b20`). 최소 크기는 작업 영역의 짧은 변 20%로 정해 세로 모니터에서도 패널을 줄일 수 있다(`997f5ee1`). 패널 크기는 여전히 다음 실행에 남기지 않는다. 별명 묻기와 교환 연출은 데스크톱 펫 그림 대신 배틀과 같은 HGSS 정면 스프라이트 첫 포즈를 DS 픽셀 2배로 그리고, 이로치는 이로치 시트를 쓴다(`219d5df6`, `79778d13`, `entry::front_sheets`). 들판 대기 화면은 이미 HGSS 정면 스프라이트였지만 이로치 색은 아직 아니다. `2105a311`(배틀 회복 결과 유지)은 Windows에서 배틀 중 회복 도구가 패널을 닫고 배틀 턴으로 넘어가 같은 문제가 없다. `55ffa841`·`ee84416e`(잔여 피해·혼란·날씨 중 기절한 쪽 숨김)는 Windows 배틀 재생에 기절 퇴장 연출이 없어(기절한 쪽은 "기절" 표시로 남는다) 해당하지 않는다. 1배 화면 픽셀 맞춤(`3ab7c3b2`)은 사용자 결정 전이라 옮기지 않았다.
5. 1차 효율 원칙은 그대로다. 패널이 닫혀 있으면 패널 비용은 0(타이머·그리기 없음)이고, 패널이 떠 있어도 움직이는 것이 있을 때만 프레임 타이머를 켠다. soak 기준(대기 20 MB·CPU 0.1% 미만)을 패널을 닫은 상태에서 계속 만족한다.

단계(각 단계가 끝날 때마다 Windows VM 화면 대조와 soak를 한다):

- W1 첫 실행 흐름과 패널 틀: 바탕화면 가방(`StarterInvitationView`, 둥실 효과 포함 여부는 P4) → 게임 패널 틀(`HGSSGameShell`: 제목, "방향키 이동 · Enter 선택", `?` 키보드 안내, 닫기, 패널 확대·축소와 가장자리 크기 조절) → 트레이너 카드 만들기와 이름 입력(`HGSSNamingScreen`) → 가방 화면. 우클릭 메뉴 항목과 Ctrl 단축키.
- W2 메인 메뉴, 파티, 요약, 트레이너 카드, 펫 이름·경험치 표시, 미니 펫.
- W3 가방·도구·상점·지닌 물건·기술머신.
- W4 조우 대기, 야생 배틀, 포획, 경험치·레벨업, 쓰러짐.
- W5 진화, 기술 습득·떠올리기, 별명 짓기.
- W6 체육관, PC, 라운지, 교환, 통신 배틀.
- W7 원작 기술 연출(`HGSSMove*`, 파티클, 소리).

Non-goals:

- macOS 세이브와의 호환·이동, 온라인 계정·동기화(1차와 같다).
- 제품 분석(Mixpanel) 전송, 자동 업데이트, 설치 프로그램, 코드 서명(1차와 같다).
- Windows 전용 새 화면. 다른 점은 우클릭 메뉴 모양과 단축키 표기뿐이다.

## Constraints and open decisions

- **P1. 화면 그리기 방식**: 제안은 지금 가방 화면처럼 Rust 소프트웨어 캔버스(`briefcase.rs`의 `Canvas`)에 macOS 도형 값을 그대로 옮기고, 글자만 GDI로 래스터라이즈하는 방식이다. 추가 런타임이 없고 패널을 닫으면 메모리를 돌려줄 수 있다. 대안인 WebView2나 GUI 프레임워크는 대기 메모리가 수십~수백 MB라 1차 효율 원칙과 ADR-0003에 어긋난다.
- **P2. 게임 규칙**: 제안은 `PetDomain`의 규칙(성장, 배틀 계산, 도구, 진화, 포획, 상점)을 Rust 코어로 옮기는 것이다. 같은 결과를 보장하려고 Swift 테스트에서 입력·결과 표를 뽑아 Rust 테스트가 같은 표를 통과하게 한다. 두 구현을 계속 함께 고쳐야 하는 유지 비용이 생긴다.
  - 파티 첫 조각(2026-12-12): `pokemon.rs`가 `refreshLocalStats`·`reconcileLocalMoves`·`LocalBattleRandom`·성별 규칙을 옮겼다. 같은 시드에서 macOS `chooseLocalStarter("Charmander", seed: 8)`와 개체값·성격·특성·능력치·기술·성별이 같다(`the_starter_matches_the_macos_one_for_the_same_seed`). 도감 자료는 `scripts/gen-catalog.py`가 macOS `PetDomain` 자료에서 Windows가 읽는 것만 뽑은 `data/catalog-v1.json`(86 KB)이다. 실행 파일에 넣고 쓸 때만 파싱해 쉬는 동안 상주하지 않는다. 새 의존성은 없다.
  - 세이브: `GameSave.party`(개체값·성격·특성 칸·HP·기술·배울 기술)를 더했다. 없는 세이브는 시작할 때 첫 포켓몬을 만든다. 스타터 경험치는 macOS처럼 `레벨 × 100`(500)에서 시작한다. 전에는 0에서 시작해 레벨 6까지 600점이 들었고, 이는 1차 스펙의 "같은 입력은 macOS와 같은 레벨" 계약과 달랐다. 이전 세이브는 레벨 하한으로 올린다(`Pet::normalize`). Windows 세이브는 아직 배포 전이다. 트레이너 카드용으로 `money`(5,000)와 `adventure_started_at`을 더했고, 이전 세이브는 날짜 없이 읽는다. 가방용 `inventory`를 더했고, 이전 세이브는 macOS 시작 도구로 읽는다.
- **P3. 원작 자산**: macOS와 같은 `private-assets`의 HGSS 자산을 실행 파일 옆 폴더로 배포한다. 배포 크기가 커지며, 자산 출처 기록은 macOS와 같다.
- **P4. 1차 효율 결정과 충돌하는 동작**: 1차는 걷기와 바탕화면 가방의 둥실 효과를 깨움 비용 때문에 뺐다(1차 D3·D4). macOS와 같게 하려면 이 둘을 넣어야 한다. 제안은 macOS와 같이 넣되 화면이 꺼지거나 잠기거나 배터리 절약 중이면 멈추는 것이다. "펫 고정"이 켜져 있으면 걷지 않는다.
- **P5. 단축키 대응표**: ⌘+ → Ctrl++(Ctrl+=도 받음), ⌘− → Ctrl+−, 그 밖의 ⌘ 조합 → Ctrl 조합, Esc·방향키·Enter·?·F1은 그대로. 실제 대응표는 W1에서 macOS `GameKeyboard`·`keyboardShortcut` 14곳을 모두 옮겨 적는다.
- **P7. 정수 픽셀 배율**(2026-12-12 사용자 요청 "화질과 픽셀이 너무 깨진다. 이를 고도화해서 작업진행해줘"): macOS 배율이 화면에서 원작 픽셀을 정수 개로 덮지 못하면 올림해서 정수로 맞춘다. 패널은 DS 한 픽셀, 바탕화면 가방은 그림 한 픽셀 기준이다. 그래서 96 DPI 화면에서는 macOS 포인트 크기보다 1.6배 크게 보인다. 픽셀 대조는 scale 1에서 그대로 한다.
- **P6. 소리**: 기술 연출과 효과음(W7)은 Windows 기본 오디오 API로 재생한다. 소리를 넣을지, 넣으면 어느 API를 쓸지는 W7 전에 정한다.
  - 결정(2026-12-13 사용자 "소리는 아직 안쓸게"): 소리는 넣지 않는다. 다시 정할 때까지 이 스펙의 범위 밖이다.
- **P8. 2026-12-13 사용자 결정**(질문 답):
  - 미니 펫을 포함한 바탕화면 펫 배치 전부를 macOS `DesktopPetLayout`에 맞춘다(조우 느낌표, 기절 표시, 진화 알림, 춤 높이와 기울기, 이로치 미니 아이콘).
  - 라운지(포켓몬센터 3D)와 그 안의 PC·상점·회복·BP 교환은 CPU 래스터라이저로 DS 해상도 256×192에 그린 뒤 기존 캔버스에 확대한다(2026-12-13 사용자 결정, 처음의 Direct3D 11 결정을 바꿈). 방 전체가 삼각형 약 2,000개이고 직교 카메라·조명 없음이라 한 프레임이 1 ms 안팎이며, 새 의존성이 없고 Mac에서 macOS 참고 이미지와 비교 테스트할 수 있다. 라운지를 연 동안에만 메시와 텍스처를 들고, 닫으면 버린다. 쉬는 동안의 타이머·메모리 기준은 그대로다.
  - 원작 기술 연출과 진화 입자는 macOS의 원작 입자 엔진(`HGSSOriginalParticleOverlay`, Particle·`HGSSMove*`)을 옮긴다. 배포 크기가 약 8 MB 늘어난다.
  - 교환과 통신 배틀은 macOS `LocalTrade`와 같은 발견·전송 프로토콜과 세이브 검증으로 넣는다. 같은 네트워크의 앱과만 직접 연결하고, 처음 연결할 때 Windows 방화벽 허용 창이 뜬다. 서버나 외부 수집은 없다.

## Evidence and completion

- Targeted checks and acceptance evidence: 단계별 픽셀 대조 테스트, `make windows-check`, Windows VM `functional-check.ps1`·`soak.ps1`.
- Verification scope/date and skipped checks: W1은 2026-12-12 Windows 11 ARM64 VM에서 `functional-check.ps1`·`soak.ps1` 통과([체크리스트](../plans/2026-12-12-windows-macos-ui-parity.md)). Windows 10·x64·고DPI 화면 확인은 남았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: 승인 뒤 1차 스펙의 non-goal과 D3·D4를 이 스펙으로 대체한다는 표시를 단다.
- Unresolved follow-ups and their active destination: 단계별 남은 차이는 체크리스트. 소리는 P6 결정대로 범위 밖이다.
