# Windows 앱 성도(2세대) 확장 따라잡기

- 상태: In progress (2026-12-20 시작)
- 승인: 2026-12-20 사용자 요청. `feature/window-app`을 main(0.4.2) 위로 rebase한 뒤 "성도 전부 다 맞춰 달라"고 했다.
- 계약: [성도 확장 명세](../specs/2026-12-17-johto-generation.md), [대사 대본](../specs/2026-12-17-johto-dialogue.md), [스타팅 가방 명세](../specs/2026-12-18-starter-briefcase-redesign.md). macOS 단계별 계획(`2026-12-17-johto-stage1`~`2026-12-19-johto-stage7`)이 규칙의 세부를 담고 있다. 이 계획은 Windows에서 달라지는 점과 순서, 검증만 적는다.

## 전제

- Windows는 macOS의 리소스(트레이너 JSON, 번역, 그림)를 그대로 읽고, 종·기술·배틀·아이템 데이터는 `apps/windows/scripts/gen-*.py`로 macOS 소스에서 만든 JSON을 쓴다. 규칙과 배틀 엔진, 화면은 Rust로 다시 구현되어 있다.
- 규칙이 macOS와 같은지는 macOS가 쓴 픽스처로 확인한다. `CrossPlatformFixtureTests`(`POKEAILDAY_WRITE_FIXTURES=1`)는 `apps/windows/data/fixtures`를 다시 쓴다. 배틀 엔진 픽스처(`src/battle/testdata`)를 만든 `WindowsBattleExport`는 저장소에 남아 있지 않으므로, 성도 기술·특성 시나리오를 담은 내보내기 테스트를 다시 만든다(커밋하지 않는 임시 테스트, 결과 JSON만 남긴다).
- 성도는 macOS처럼 항상 켠다(`JohtoRelease.isEnabled` = true). 관동만의 동작은 테스트에서 `johto: false`로 확인하지 않고, 0.4.x macOS와 같은 결과만 맞춘다.
- `private-assets`는 main이 가리키는 `744451e3`으로 맞추고 `scripts/prepare-private-assets.py`로 앱 리소스 사본을 복원했다(2026-12-20).
- Windows 규칙(`apps/windows/AGENTS.md`)은 그대로 지킨다. 새 화면도 UI 스레드에서 막히지 않고, 쉬는 동안 타이머를 두지 않는다.

## 단계

각 단계는 실패하는 테스트(가능하면 macOS 픽스처) → 구현 → `make windows-check` 순서로 진행한다. 화면이 있는 단계는 Windows VM에서 기능 검사(`functional-check.ps1`)와 `soak.ps1`을 돌린다.

### W1. 251종 기반 (macOS 1·2단계)

- [x] 데이터 재생성: `gen-catalog.py`, `gen-battle-data.py`(251종, 새 기술 32개, 특성 14개). 그림 251종 로드 범위, 종 이름 251개, 기술 설명.
- [x] 배틀 엔진: 새 기술 32개(기존 핸들러 17, 공격 규칙 8, 상태 규칙 7)와 특성 14개, 화염자동차·플레어드라이브의 해동. macOS 내보내기로 만든 시나리오 픽스처로 확인한다.
- [x] 계보·하트비늘(진화 전 단계 기술), 합법성(`link` 교환 검증, 스케치), 교환 호환(`acceptsJohto`, 거절 문구 `상대가 앱을 업데이트하면\n이 포켓몬을 받을 수 있어요.`), 세이브 버전 3.
- [x] `CrossPlatformFixtureTests`로 `data/fixtures` 재생성, 교환 메시지·합법성 픽스처 통과.
- 메모: 성도 배틀 시나리오는 임시 macOS 테스트 `WindowsJohtoExport`로 `src/battle/testdata/johto.json`(48개)을 만들었다. `CrossPlatformFixtureTests.linkBattles()`는 Debug 빌드에서 스택이 넘쳐 크래시하므로 `SWIFT_OPTIMIZATION_LEVEL=-O`로 돌린다. Windows 세이브는 macOS와 형식이 달라 세이브 버전 3은 필요 없다(새 필드는 `serde(default)`).

### W2. 진화 (macOS 3단계)

- [x] 2세대 레벨 진화와 배루키, 태양의돌, 지닌 도구 교환 진화(금속코트·왕의징표석·용의비늘·업그레이드)와 BP 판매, 금속코트·왕의징표석 배틀 효과.
- [x] 친밀도(증감, 220 진화 7종, 이브이 낮·밤, 은혜갚기·화풀이 위력, 교환 뒤 기본값, 저장).

### W3. 만남 (macOS 4단계)

- [x] 출현표(배지 단계별 2세대, 아기 포켓몬, 초희귀 상한), 배회 전설 3마리, 루기아·칠색조·세레비.
- 메모: 포크 이전 macOS 변경 중 Windows에 없던 출현 규칙(배지별 진화 비율, 최근 다섯 마리 재추첨)도 함께 옮겼다. `encounters.json`은 성도가 켜진 macOS로 다시 만들었다(배지 0·2·5·8, 레벨 5~60, 낮·밤, 정전기 선두, 희귀 출현 훑기 982건).
- [x] 스타팅: 지방 선택 가방 화면(관동·성도 6마리), 데스크톱 초대에 두 가방. 레드 승리 보상은 도메인(`pending_red_reward`, `claim_red_reward`)과 화면(`ui/red_reward.rs`)까지 옮겼고, 패널 연결은 W4 화면과 함께 한다.
  가방 판 5장(약 15 MB)은 첫 실행 창이 떠 있는 동안만 들고, 스타팅을 고르면 창과 함께 해제한다.
  가방 판 그림은 private-assets의 무손실 WebP다. `image-webp`로 WebP를 그대로 읽는다(`sprite::load_png`가 확장자로 고른다). `sips` PNG 변환본과 8장 모두 픽셀이 같았다.
- [x] 모든 배틀 대기 화면을 들판으로(`c092492d`). `ui/classic_wait.rs`와 설정의 배틀 대기 화면 행을 없앴고, 세이브의 `classic_waiting`은 읽고 버린다.

### W4. 상대 (macOS 5단계와 0.4.2 상대 강화)

- [x] 그린·레드 대전(HGSS 파티, 등장 대사, 레드의 은빛산 싸라기눈). 성도 이전부터 Windows에 없던 기능이지만 루기아·칠색조·세레비 출현과 레드 승리 보상이 여기에 걸려 함께 옮긴다(사용자 결정 2026-12-20). 출현표의 `requires_special_victories`도 실제 격파 기록으로 판정한다.
- [x] 일반 트레이너 19직업(새 5직업, 상금 계수, 친밀도 255, 친밀도·도구 교환 진화를 거슬러 내려가기), 관동 재대결 원작 종 되돌리기.
- [x] 성도 체육관 8곳(파티·기술·지닌 도구·6V·회복약, 상금, 기술머신), 성도 재대결 일정. `hasReceivedJohtoGymMachines`는 성도 이전 macOS 세이브의 보충용이라 Windows에는 필요 없다.
- [x] 실버(주간 기회, 배지별 파티, 스타팅 타입), 사천왕·목호(한 명씩, 패배 처리), 대사 4시점(`battle/dialogue.rs`, macOS `JohtoDialogue.swift`에서 생성), 상대 회복약 AI.
- [x] 화면: 관동 배지 ◀▶ 성도 배지 ◀▶ 사천왕 ◀▶ 보스 페이지(`ui/badges.rs`), 트레이너 카드의 성도 배지 줄, 성도 재대결 알림(`notices.rs`), 성도 상대의 등장 그림·문구·컷인 여부, 레드 보상 화면 연결. 회복약 판매는 main 변경과 함께 끝났다.
  - 검증: macOS에서 내보낸 성도 상대 파티 88건(`testdata/parties.json`)이 종·레벨·능력치·성격·특성·기술·도구·친밀도까지 같다.
  - 대전 연출(2026-12-20): `trainer_appearance`(들어오기 x 336→224 23프레임, 승자 서 있기, 들판 대화 자리)와 레드 타일 와이프(`red-transition-0`). `make windows-build`가 `HGSSGymLeaderArtwork` 폴더 전체를 복사해 사천왕·목호·실버 앞모습과 레드 문양도 들어간다.
  - macOS와 다른 점: 레드 와이프 바탕은 `battlefield-general-0` 고정, 끝 문장 페이지에서도 트레이너가 서 있다(macOS에 없는 페이지), 전투 종료 페이드(`LocalBattleExitTimeline`)는 원래 Windows에 없다.
  - 성도 배지 획득 화면은 0.4.4에서 macOS에 생겨 W7에서 옮겼다.
  - Windows 알림은 macOS의 매주 반복 알림 대신 앞으로 몇 주치를 따로 예약한다(관동과 같은 방식).

### W5. 확장 (macOS 6단계)

- [x] 알: 라운지 키우미집 할아버지(17, 11), 받는 조건, 토큰 부화, 알 메모, 부화 장면(`HGSSEggHatchTimeline.json`), 이름 짓기.
  - 도메인 완료(`battle/egg.rs`): 배지 3개부터 한 번에 하나, 알이 파티 한 칸을 차지(`party_room`, 포획·PC·교환에 반영), 토큰 3,000당 한 주기, 메모 4단계, 부화(Lv.1, 친밀도 120, 몬스터볼).
  - 화면(2026-12-20): 라운지 할아버지(`lounge-actor-gsoldman1`, 원래 자리의 센터 손님은 `lounge-actor-fishing-2`)와 제안별 대사, 파티의 알 칸과 알 메모(`summary::draw_egg`), 부화 장면(`ui/egg_hatch.rs`, 30 Hz 타이머는 울음 프레임에서 멈춤) 뒤 이름 짓기, 부화 알림 `hatch-<알 ID>`. 남은 것: Windows 실기 확인, 껍질 파편은 macOS처럼 단순 궤적(SPA 미이식).
- [x] 안농 28모습(출현, 모은 기록, 요약의 "모은 모습" 페이지), 낮과 밤 출현 무게.
  - 도메인 완료(`battle/unown.rs`): 출현 시 모습 추첨(못 모은 모습 절반, A–Z 뒤 !·?), 포획·교환 기록, 세이브·전송 JSON의 `unownForm`, 합법성 검사. 낮과 밤 무게는 W3에서 끝났다. 그림 키(`201-k`)를 쓰는 화면과 요약 페이지가 남았다.
  - 화면(2026-12-20): 파티·PC·교환·요약·이름 짓기·펫·들판 그림이 모습 키를 쓰고, 요약에 "모은 모습" 페이지가 있다. 배틀 화면도 `Side.unown_form`으로 `201-k-front-male.png`를 읽는다.

### W6. 근처 대전·교환과 마무리 (macOS 7단계)

- [x] 링크 배틀 `VERSION`을 macOS 0.4.2 (57)로 올리고 `link-battles.json`을 macOS로 다시 만든다.
- [x] 영어 문구 누락(`every_rejection_has_english`, 설정 "켜기"). `make windows-check` 통과(2026-12-20, 520개). 이번 변경과 무관하게 영어가 없는 기존 문구 9개(근처 교환·대전 안내, 진화 취소 단축키 등)가 남아 있다.
- [ ] Windows VM: 기능 검사, soak, 성도 포켓몬 교환·대전을 macOS 0.4.2와 한 판씩.

### W7. main 0.4.5 (61) 따라잡기 (2026-12-23)

승인: 2026-12-23 사용자 요청 "main rebase 해줘. 충돌 부분은 main의 기준에 맞게 window에서도 정상 동작하게금 추가 개발". 규칙과 문구는 main의 macOS 명세·코드를 그대로 따른다.

- [x] 규칙: 알 한 주기 10,000토큰, 배회 전설 30·50 만남, 성도 희귀 출현 개방 조건, 재대결 주 1회, 사천왕 회차(지면 처음부터, 목호 승리 시 전체 회복), 그린(일요일 18~24시)·레드 재대결. `encounters.json`·`parties.json`·`johto.json`은 macOS에서 다시 내보냈다.
- [x] 화면: 배지 케이스의 회차·재대결 표시, 메뉴 배지 아이콘(최신 배지 → 왕관 → 챔피언 리본), 성도 배지 획득 화면(`성도 배지 {count}/8`), PC 파티 칸의 알, 배틀 중 요약에서 대표 바꾸기 막기, 사천왕 포기 확인 줄, 상대 트레이너 퇴장 연출.
- [x] 설정의 데이터 초기화([명세](../specs/2026-12-21-local-data-reset.md)). Windows에서는 새 프로세스(`--after <pid>`)가 이전 프로세스 종료를 기다린다. 설정과 분석 프로필 ID는 세이브 안에 있어 함께 지워지고 새로 만들어진다. PC별 `$device_id`는 남는다.
- [x] 첫 활동 안내와 종료 분석([명세](../specs/2026-12-21-first-activity-guide-and-quit-analytics.md)): 예약 토스트 2개, `app_quit`, `claudeCodeFound`·`codexFound`, 이벤트 스키마 6. 종료 기록은 큐 파일에 저장될 때까지 최대 1초 기다리고 다음 실행 때 보낸다. 토스트를 누르면 패널이 열리고 `activity_guide_opened`를 기록한다(W8).
- [x] 1배율(96 DPI) 펫도 정수 픽셀로 그린다. 그림이 넘치는 크기에서만 그리는 면을 키운다(사용자 결정 2026-12-23).
- [x] GitHub 프로필 펫([macOS 명세](../specs/2026-12-21-github-readme-pet-gif.md), [Windows 차이](../specs/2026-12-23-windows-github-profile-pet.md)): 2026-12-23 사용자 요청으로 옮겼다. 테스트와 화면·GIF 그림은 확인했고, 실제 GitHub 계정과 Windows 실기 확인이 남았다.
- [ ] Windows 실기: 위 화면과 초기화 재시작, 토스트, `soak.ps1`. Windows 측정 남음.

### W8. macOS와 남은 차이 메우기 (2026-12-23)

사용자 요청("지금 macOS와 차이나는 거 있으면 추가 개발해")으로 코드를 대조해 찾은 차이다. 이미 승인된 macOS 동작이므로 새 명세 없이 기존 계약을 따른다.

- [x] 배틀 연출(`ui/feedback.rs`, `adventure.rs`의 `pages`): 교체(돌아오기·내보내기·강제 퇴장), 볼 던지기와 포획, 기절, 능력치 화살표, 날씨, 지속 피해, 혼란, 대타출동 인형, 여러 번 맞는 기술의 타격별 페이지, 배틀 끝 페이드.
- [x] 재생 속도와 순서: 경험치 바와 패배 페이드가 30 Hz로 절반 속도였던 것을 60 Hz로 고쳤다. 등장 특성 페이지는 배틀 시작 연출이 끝난 뒤에 나온다.
- [x] 기술 중 HP 바와 그림자 숨김(`HGSSMovePresentationFlags.json`), 배틀 배경(그린·근처 대전은 건물, 레드는 시간대별 눈밭)과 레드 와이프 바탕.
- [x] 배틀 중 회복: 카드와 배틀 HP 바가 함께 차오르고, 다음 입력에서 도구를 쓴다. 배틀 중에 걸린 상태 이상이 회복 화면에 반영되지 않던 문제도 고쳤다.
- [x] 진화 장면의 앞모습 애니메이션, 교환·대전 목록의 3명씩 넘기기(`NearbyPage`), 받으면 진화하는 교환 안내, 만남 유인, 상대 교체 선택, 패널 위치·크기 기억.
- [x] 예약 토스트 클릭: `pokeailday-pet:` URL 스킴(HKCU)으로 앱을 열어 첫 활동 안내는 패널을, 재대결 알림은 배지 화면의 해당 관장을 보여 준다. 스킴은 정해진 18개 값만 받는다.
- [x] macOS 0.4.6까지의 변경: README 펫을 하트골드 앞모습으로 그리고 9마리의 방향을 바로잡음, 1번이 기절하면 다음 포켓몬이 대신 올라감, 재시도 3번 뒤 멈춤, `github_pet_*` 이벤트와 `githubPetStatus`(스키마 7), 간호사의 충전 안내 4단계.
- [x] 대표 펫(`GameSave::lead_index`): 1번이 기절하면 데스크톱 펫, 경험치 바, 트레이 이름, 토큰 경험치가 macOS처럼 기절하지 않은 다음 포켓몬으로 넘어간다. 그전에는 기절한 1번이 그대로 나오고 경험치도 받았다. macOS와 달리 배틀 문장이 끝나기 전에 바뀔 수 있다.
- 다르게 둔 것: 배틀 페이지는 재생 중에도 Enter로 넘길 수 있다. 재대결 토스트가 지난 시간의 것이면 별도 안내 줄 없이 배지 화면의 일정으로 보여 준다. 레드의 배경 시간대는 세이브에 두지 않아 이어서 하는 배틀은 다시 연 시각을 따른다. 요약의 기술 설명은 어디를 눌러도 닫힌다. 로컬 체육관 배틀 끝의 결과 문장은 Windows에만 있다.
- [ ] Windows 실기: 위 연출의 프레임 속도, 토스트 클릭, `soak.ps1`. Windows 측정 남음.

## 이 계획에 넣지 않은 것

함께 고친 main의 변경: 돈 표기(`N원`, 영어 `$N`, `5bbf619b`), 근처 대전 거절 사유 `unavailable`·`retryLater`, 회복약(필드·배틀 사용, 상점 6배지).

성도와 관계없는 main의 macOS 변경( 병렬 작업 토큰 감쇠, 업데이트 알림, 펫 메뉴 안내, 근처 초대 개편, 패널·펫 픽셀 맞춤 등)은 따로 정한다. 실패하는 테스트가 그 변경에 걸리면 이 계획에서 함께 고치고 여기에 적는다.
