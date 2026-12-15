# Windows macOS UI 이식 체크리스트

Spec: [Windows 앱 — macOS 앱 UI 전부 옮기기](../specs/2026-12-12-windows-macos-ui-parity.md)

각 화면은 macOS 스냅샷(`ImageRenderer`, scale 1)과 Windows 렌더를 픽셀로 대조한다. 기준 PNG는 저장소에 넣지 않고, 대조 테스트는 `POKEAILDAY_MACOS_REFERENCE` 폴더가 있을 때만 돈다(가방 그림 대조와 같은 방식).

## W1 첫 실행 흐름과 패널 틀

- [x] 공용 부품: `HGSSFrame` 계단 모서리, 대화창 틀(`HGSSFieldDialogueFrame`), 필드 창 9-slice(`field-window.png`), 예/아니요(`HGSSFieldChoices`), `HGSSButtonStyle`, `HGSSBallMark`
- [x] 글자: Galmuri11·Galmuri9·Galmuri11-Bold, `hgssMediumText`(0.8pt 겹쳐 그리기), 줄 간격·줄바꿈·`minimumScaleFactor` 축소
- [x] 게임 패널 틀 `HGSSGameShell`: 그림자·베젤·제목·안내 문구·`?`·닫기, 표시 배율과 확대·축소, 가장자리 크기 조절, 드래그 이동
- [x] 키보드 안내 `HGSSKeyboardHelp`(⌘ 표기는 Ctrl로)
- [x] 바탕화면 가방 `StarterInvitationView` 둥실 효과(절전·화면 꺼짐·잠금이면 멈춤)
- [x] 트레이너 카드 만들기 `HGSSTrainerSetupFlow`: 남녀 선택, 확인, 이름 입력 `HGSSNamingScreen`(한글 조합 `HangulComposer`), 이름 확인
- [x] 가방 화면을 패널 안으로 옮기기(지금의 별도 창 대신)
- [x] 펫 우클릭 메뉴: 펫 고정, 미니 펫, 이름 표시, 경험치 표시, 크게 (Ctrl++), 작게 (Ctrl+−), 종료. 체크 상태와 크기는 세이브 `display`에 저장한다. 크기는 macOS `stepPetScale`처럼 그림이 달라지는 다음 단계로 가고, 펫 중심을 지키며 작업 영역 안에 둔다. 걷기·미니 아이콘·이름·경험치 그림은 W2에서 이 값을 읽는다. Ctrl++/Ctrl+− 키는 macOS처럼 게임 패널이 열려 있을 때 받으므로 W2 메인 패널과 함께 연결한다.
- [x] Windows VM 대조 스크린샷, `functional-check.ps1`·`soak.ps1`

### W1 대조 결과(2026-12-12, macOS `ImageRenderer` scale 1)

- 글자 밖 픽셀이 macOS와 같다(채널 차이 8 이하): 패널 틀, 대화창, 예/아니요, 키보드 안내, 남녀 선택, 이름 입력, 가방 고르기 화면.
- 글자 안은 Core Text가 획을 조금 두껍게 그려 가장자리 픽셀이 최대 165까지 다르다. 170을 넘는 차이(글자가 어긋난 경우 약 200)만 불일치로 센다.
- 가방 미리보기: `scaleEffect(1.18)`로 다시 샘플링한 가방 가장자리만 최대 33 차이가 난다. 원, 포켓몬 그림, 대화창과 버튼은 8 이하다.
- 바탕화면 가방: 0.3125배 축소와 겹친 글자 그림자는 픽셀 단위로 재현하지 않았다. 평균 채널 차이가 가방 4.0, 글자 7.6이고, 테스트는 5와 9를 넘으면 실패한다.
- 측정으로 정한 값: 버튼 글자는 버튼 위에서 10.5pt(키보드 안내 버튼은 macOS가 0.8pt 위 소수 위치에 놓아 9.7pt), 그림을 반으로 줄일 때 macOS는 가로는 가운데 픽셀, 세로는 아래에서 잰 가운데 픽셀을 고른다, GPOS 커닝을 적용한다, 그림자 sigma는 radius와 같다.
- 패널 확대·축소: 가장자리를 끌면 비율을 지키며 0.8~2.4배와 화면의 20~90% 안에서 바뀐다. 크기는 아직 저장하지 않는다.
- 트레이너 카드는 스타터를 고를 때 함께 저장한다. 스타터를 고르기 전에 앱을 끝내면 다음 실행에서 카드부터 다시 만든다.

### W1 VM 확인(2026-12-12, Windows 11 ARM64 26300 한국어, 1024×768, 96 DPI)

- `functional-check.ps1` 전 항목 통과: 바탕화면 가방 → 패널 → 남녀 선택 → 한국어 키보드로 R·H·F·E·M 입력이 "골드"로 조합 → 가방 → 파이리 → 펫, Esc로 패널 닫기와 가방 복귀, 세이브에 트레이너 카드(골드, male, UUID) 저장.
- 첫 실행에서는 첫 로그인 직후 뜬 Edge 창이 포커스를 가져가 키 입력이 패널에 가지 않았다. 앱 문제가 아니라 검사 환경 문제라 검사 시작 때 Edge를 닫는다.
- `soak.ps1` 통과: 사설 메모리 쉬는 동안 2,452 KB, 작업 중 증가 60 KB, CPU 쉬는 동안 0%·작업 중 0.21%, GDI 0.

### 픽셀 정렬(2026-12-12 사용자 요청 "화질과 픽셀이 너무 깨진다")

- 원인: 96 DPI에서 macOS 배율을 그대로 쓰면 패널은 DS 한 픽셀이 화면 1.25픽셀, 바탕화면 가방은 그림 한 픽셀이 0.625픽셀이 되어 줄마다 굵기가 달랐다. macOS는 Retina에서 같은 값이 2.5·1.25 기기 픽셀이라 덜 보인다.
- 패널: 배율을 DS 한 픽셀이 화면 정수 픽셀이 되도록 올림한다(`shell::whole_pixels`). 96 DPI에서 0.625 → 1.0(패널 532×432), 150%에서 0.9375 → 1.0. 가장자리 크기 조절도 이 단계로만 움직이고, 화면의 20~90% 제한은 그대로다.
- 바탕화면 가방: 그림 한 픽셀을 화면 한 픽셀 이상 정수로 그리도록 배치 배율을 키운다(96 DPI 288×218). 둥실 효과도 화면 픽셀 단위로 움직인다.
- macOS 대조 테스트는 scale 1 그대로라 7개 모두 통과한다. 화면에서 macOS보다 패널과 가방이 1.6배 크게 보이는 것은 이 결정 때문이다.

### W1 마감 VM 확인(2026-12-12, 같은 VM)

- `functional-check.ps1` 47개 통과: 정수 배율(scale 1), 펫 우클릭 메뉴 열림, "크게"로 폭 증가와 중심 유지, 펫 고정·크기 세이브 저장.
- 검사 환경 보정: 재부팅 직후 열린 시작 메뉴를 Esc로 닫고, Explorer 재시작 뒤 작업 표시줄을 60초까지 기다린다. 재부팅 직후 VM이 느리면 토큰 줄이 적게 써져 레벨 검사가 실패할 수 있어 쓴 줄 수를 기록한다.
- `soak.ps1` 통과: 사설 메모리 쉬는 동안 2,408 KB, 작업 중 증가 16 KB, CPU 쉬는 동안 0.047%·작업 중 0.909%, GDI 0.

## W2 메인 메뉴, 파티, 요약, 트레이너 카드, 펫 이름·경험치, 미니 펫

- [x] 펫 이름·경험치 표시 `PetNameplate`(`nameplate.rs`): 이름은 Galmuri9 10 px 무안티앨리어싱에 잉크 외곽선 1 px, 잉크가 있는 줄만 남긴다. macOS Core Text로 그린 "파이리"와 픽셀이 같다(`the_name_matches_the_macos_render`). 경험치 막대는 52×4 pt, 잉크 테두리·회색 트랙·파란 채움(레벨 안 진행률, Lv.100은 빈 막대). 발 아래 4 pt에 가운데 정렬한다. 글꼴은 실행할 때 한 번 읽어 이름 그림만 남기고 버린다(Galmuri9 4.6 MB를 상주시키지 않는다). 막대는 채움 픽셀이 바뀔 때만 다시 그린다.
- [x] 미니 펫: `PokemonMenuIcons/menu-<dex>.png`를 macOS `halfSizeScale`처럼 보이는 크기가 일반 그림의 절반 이하가 되는 정수 배율로 그린다.
- 차이(효율 때문에 남긴 것): macOS는 춤출 때 그림만 뛰고 이름표는 제자리지만, Windows는 창을 옮기는 방식이라 이름표도 함께 뛴다. 경험치가 0.6초 동안 차오르는 애니메이션은 없다. 이름 배율은 macOS `PetPixelGrid`가 1.5픽셀 미만이면 맞추지 않는 것과 달리 항상 정수 픽셀(최소 1)이다.
- VM 확인(2026-12-12): `functional-check.ps1` 50개 통과. "미니 펫"이면 120×147 → 96×108, "이름 표시"를 끄면 108 → 96으로 줄고 창 위쪽은 그대로다.
- [x] 펫 클릭으로 게임 패널 열기, 메인 메뉴 `main_menu.rs`, `app/panel.rs`: 펫을 누른 채 끌기 거리(`DragDetect`, 기본 4 px)를 넘지 않고 떼면 연다. macOS `DragGesture(minimumDistance: 5)`가 실패하면 탭인 것과 같다. 넘으면 기존처럼 창을 옮긴다. 패널이 열려 있을 때 펫을 다시 누르면 닫는다(`toggleStatusByUser`). 위치는 `PixelPanelPlacement`처럼 펫 오른쪽 12 pt(자리가 없으면 왼쪽), 펫 세로 중앙, 작업 영역 안 8 pt다. 메뉴는 라운지가 있는 순서(포켓몬·배틀·가방·라운지·배지·트레이너 이름·설정), 2열 격자, 방향키·숫자로 커서, 마우스를 올리면 커서가 따라온다. Esc·닫기 버튼으로 닫는다. 글꼴(12.6 MB)과 메뉴 아이콘은 열 때 작업 스레드가 읽고 닫을 때 버린다. 쉬는 동안 펫은 이 파일을 들고 있지 않고 UI 스레드는 파일을 읽지 않는다.
  - macOS 기준은 `ImageRenderer`가 아니라 실제 패널을 `cacheDisplay`로 찍은 그림이다(`WindowsReferenceExport.w2`, zoom 1.6 = 1 pt당 1 px). 실제 렌더러는 1 pt 선의 `HGSSFrame` 계단 모서리를 계단 가운데를 지나는 45° 사선으로, 행마다 2 px 폭으로 그린다. 메뉴 버튼(`pixelPanel(lineWidth: 1)`)은 `chamfer_path`로 이를 따른다. 사선 경계가 표본 위에 놓이지 않도록 다각형 채우기를 4×4에서 8×4 표본으로 바꿨다(1/4 픽셀 경계는 그대로 정확하다).
  - 대조(`main_menu_matches_the_macos_render`, 커서 0·2): 콘텐츠 영역에서 허용치 24 밖의 픽셀은 32개 이하다. 남는 것은 실제 렌더러가 글자를 조금 더 굵게 그리는 차이와 사선·직선 이음 픽셀(알파 약 0.13)이다. 셸은 `shell_matches_the_macos_render`가 따로 본다.
  - 아직: Enter·클릭으로 고른 항목은 다음 W2 항목(파티·요약·트레이너 카드)과 W3~W6 화면이 생길 때 연결한다. macOS처럼 패널 위치·줌을 기억하지 않고 열 때마다 펫 옆에 기본 크기로 연다.
  - VM 확인(2026-12-12, Windows 11 ARM64): `functional-check.ps1` 57개 통과(클릭으로 열림, 펫은 그대로, 펫 옆, 정수 픽셀 배율, 2초 안 응답, Esc로 닫힘, 다시 누르면 닫힘). 드래그 이동도 그대로 통과했다. soak 통과: 쉬는 동안 사설 메모리 2,436 KB·CPU 0%, 작업 중 CPU 0.442%, 작업 중 사설 메모리 증가 72 KB, GDI 0.
- [x] 파티 `ui/party.rs`: 메인 메뉴 "포켓몬"에서 Enter·클릭으로 연다. 카드(대표·선택 아트, 볼, 아이콘, 이름과 그림자, 성별, HP 막대 2 pt 단위, 레벨·HP 숫자 스프라이트, 배울 기술이 있으면 노란 "!"), 빈 칸, 상황 메뉴(능력 보기·도구·순서 바꾸기·이름 바꾸기·그만두기, 반대쪽 열 아래), 안내 막대와 돌아가기. Esc는 메뉴 → 파티 → 메인 메뉴 순서로 한 단계씩 나간다. 선택한 아이콘은 `HGSSPartyBounce`처럼 HP 비율에 따라 0.2/0.3/0.4초마다 오르내리고, 이 타이머는 파티가 보일 때만 켠다. Windows 애니메이션 끄기 설정이면 움직이지 않는다. 파티 아트·아이콘·도감 계산은 패널을 열 때 작업 스레드가 한다.
  - 대조(`party_matches_the_macos_render`, 파티·상황 메뉴): 허용치 24 밖 32개 이하. 실제 렌더러는 1x 배율에서 2배 픽셀 아트 경계를 이웃과 섞으므로, 우리 그림 3×3 이웃 범위 안의 값은 같다고 본다(`differing_resampled`, Retina 화면에서는 보이지 않는 차이). 참조 그림은 이름 그림자를 위로 2 px 찍지만 코드(`shadow(y: 2)`)와 실제 화면은 아래라 Windows는 아래로 그리고 이름 칸은 글자 영역으로 비교한다.
  - 연결 완료: 요약·도구는 각 항목에서, 순서·대표·이름은 아래 "파티 순서·대표·이름" 항목에서 연결했다. 상태 이상·기절 배지는 Windows에 상태 이상이 생길 때 그린다.
  - VM 확인(2026-12-12): `functional-check.ps1` 60개 통과(파티 열림·응답, 상황 메뉴, Esc로 메인 메뉴 복귀, 세이브에 파티 저장). soak 통과: 쉬는 동안 사설 메모리 2,436 KB·CPU 0%, 작업 중 CPU 0.458%, 작업 중 사설 메모리 증가 128 KB, GDI 0.
- [x] 요약 `ui/summary.rs`(`PartyPokemonSummaryView`): 파티 상황 메뉴 "능력 보기"로 연다. 포켓몬 정보(도감 번호·이름·타입 아이콘·성격·상태·성장 곡선 경험치와 다음 레벨까지·경험치 막대), 능력(HP 막대, 성격이 올리고 내리는 능력치 빨강·파랑, 특성과 설명 두 줄, 볼·이름·성별, Lv., 앞모습, 표시 기호, 지닌 물건), 싸울 기술(타입·이름·PP, 빨간 커서) 세 페이지를 ←→와 탭으로 넘긴다. 아래 터치 화면은 파티 칸(현재 포켓몬 빨간 테두리, 같은 칸을 누르면 능력 페이지), 회복·대표 중(비활성 50%) 버튼, 취소다. ↑↓는 파티를 오가고 마지막에서 아래 버튼 줄로 간다. Esc·취소는 파티로 돌아간다.
  - 자료: 카탈로그에 성장 곡선 표·종별 성장 속도·한국어 종 이름·성격 한국어/영어 이름·특성 설명(한국어/영어)·기술 영어 이름을 더했다(115 KB, 실행 파일 1.26 MB). 경험치는 `experienceOnGrowthCurve`를 배틀 잔여분 없이 옮겼다(Lv.5 파이리 135·44가 macOS와 같다).
  - 대조(`summary_matches_the_macos_render`, 세 페이지): 글자 밖은 모두 같고(볼 표시는 `pixelScale: 2`로 24 pt 틀 가운데 20 pt), 남는 것은 참조 캡처가 위로 그린 글자 그림자뿐이다(1페이지 0, 2페이지 28, 3페이지 42 픽셀, 한도 64).
  - 2026-12-14: 기술 위 Enter·클릭은 `MoveInformationPanel`(456pt 종이 창, 타입·분류, 위력·명중·PP, 설명, 돌아가기)을 열고 Enter·Esc로 닫는다. 클릭은 창 어디든 닫는다(macOS는 돌아가기 버튼만). 회복은 macOS `bagRecoveryOnly`처럼 회복 주머니 하나만 보이는 가방을 열고 Enter가 바로 사용한다. 테스트 `a_move_opens_its_information`.
  - 아직(당시): 배울 기술 창은 배틀 화면(W3)과 함께, 대표로는 포켓몬이 둘 이상이 되는 포획(W4)과 함께 연결한다. 기절 때 흑백 그림은 기절이 생길 때 넣는다.
  - VM 확인(2026-12-13): `functional-check.ps1` 62개 통과(요약 응답, ←→ 세 페이지, Esc로 파티 복귀).
  - 파티 방향키는 macOS `GamePartyNavigation`처럼 끝을 지나면 돌아가기 버튼으로 간다(`keys::party_move`).
- [x] 트레이너 카드 `ui/trainer_card.rs`(`HGSSTrainerCardScreen`): 메인 메뉴 "트레이너 카드"로 연다. 앞면(ID No.·이름·용돈·포켓몬 도감·배지·모험을 시작한 때, 남녀 트레이너 그림), 뒷면(배지 날짜 두 줄, 통신 배틀 승패), 카드 커서의 흰 테두리, 아래 안내 문구(버튼 앞 공간에 맞춰 최대 70%까지 줄임)와 배지·이름 바꾸기·돌아가기 버튼, 배지 케이스(관동 줄)를 그린다. Enter·클릭은 카드를 0.14초씩 좁혔다 펴며 뒤집고, 이 타이머는 뒤집는 동안만 켠다(애니메이션 끄기면 바로 바뀐다). ←→↑↓는 macOS 규칙대로 카드와 버튼을 오가고 Esc는 메인 메뉴로 돌아간다.
  - 세이브: `GameSave.money`(기본 5,000)와 `adventure_started_at`(스타터를 고른 때, Unix 초)을 더했다. 이전 세이브는 날짜가 없어 macOS처럼 "--- --, ----"로 보인다. ID는 `TrainerProfile.idText`처럼 UUID 앞 32비트를 여섯 글자로 바꾼다.
  - 대조(`trainer_card_matches_the_macos_render`, 앞면·뒷면·버튼 커서·배지 케이스): 허용치 24 밖 64개 이하로 통과.
  - 2026-12-14: 이름 바꾸기는 macOS `HGSSTrainerSetupFlow(current:)`처럼 이름 입력부터 열고(7자, 외형 그림 아이콘), "너의 이름은 …구나?" 확인 뒤 저장한다(ID는 그대로). 취소하면 카드로 돌아간다. 테스트 `the_card_edit_names_then_confirms`(Windows 대상 앱 모듈이라 Mac에서는 clippy로만 컴파일된다).
  - 아직(당시): 이름 바꾸기는 이름 입력 화면을 카드 편집으로 다시 쓰는 단계에서, 배지 날짜·획득 배지는 체육관(W5)에서, 통신 배틀 승패는 교환·배틀(W3·W6)에서 채운다.
  - VM 확인(2026-12-13): `functional-check.ps1` 64개 통과(카드 응답, 뒤집기, 배지 케이스, Esc로 메인 메뉴 복귀). soak 통과: 쉬는 동안 사설 메모리 2,460 KB·CPU 0%, 작업 중 CPU 0.449%, 작업 중 사설 메모리 증가 12 KB, GDI 0.
- [x] Ctrl++/Ctrl+− 패널 단축키: macOS `PetDisplayShortcut`처럼 게임 패널에서 Ctrl++(Ctrl+=, Ctrl+Shift+=, 숫자패드 +)와 Ctrl+−를 누르면 펫 크기가 바뀌고, Ctrl+Q(`AppQuitShortcut`)는 앱을 끝낸다. 패널은 펫 창에 메시지를 보내 우클릭 메뉴와 같은 경로를 탄다(`keys::AppShortcut`, `WM_APP_SHORTCUT`). macOS처럼 패널 자체 크기는 가장자리를 끌어 바꾼다.
- [x] 걷기 `walk.rs`(`FloatingPetPanel`의 `PetRoam`·`WindowEdgeWalk`·낙하·깡충 뛰기): "펫 고정"을 끄면 펫이 아래로 떨어져 바닥(작업 표시줄 위)이나 다른 앱 창의 드러난 윗변에 선다. 에이전트가 일하는 동안은 120~300 pt 구간을 초당 30 pt로 걷고, 걷는 쪽을 보도록 그림을 뒤집으며(`mirrorsSprite`, 단데기·홍수몬 예외), 8~20초마다 28 pt 깡충 뛰고, 창 끝에서 5번에 2번은 떨어진다. 드래그를 놓거나 크기·이름표가 바뀌어도 다시 떨어진다(크기 변경 전 서 있던 창 윗변에는 다시 설 수 있다).
  - Windows 차이: Dock이 없으므로 Dock 위 점프·Dock 선반은 없다. 다른 창은 위치·크기만 읽는다(`EnumWindows`, `DWMWA_EXTENDED_FRAME_BOUNDS`; 보이지 않거나 최소화·다른 가상 데스크톱·도구 창·높이 60 pt 이하 제외). 제목·픽셀은 읽지 않는다. 이를 위해 `windows-sys`에 `Win32_Graphics_Dwm` 기능을 더했다(새 크레이트 아님, dwmapi는 모든 Windows 10에 있다).
  - 효율(P4): 걷기 타이머(30 fps)는 떨어지는 동안과 에이전트가 일하는 동안에만 켜고, 숨김·화면 꺼짐·잠금·드래그 중에는 끈다. 배터리·절전 중에는 돌아다니지 않고 떨어지는 동작만 15 fps로 마친다. 창 목록은 걷는 동안 0.25초마다, 서 있는 창은 매 프레임 다시 읽는다. 위치는 멈출 때 한 번 저장한다.
  - 확인: `walk.rs` 테스트(바닥 착지·창 위 착지와 걷기·가린 윗변·창이 닫히면 떨어짐·깡충 높이), `keys` 단축키 테스트. VM(2026-12-13) `functional-check.ps1` 69개 통과: 고정 해제 시 바닥 착지(아래 590 → 718, 바닥 720), 착지 후 CPU 0%, 일하는 동안 걷기, 걷는 중 응답, 걷는 동안 CPU 1.25%. 다른 창 위 걷기는 VM에 열린 창이 없어 단위 테스트로만 확인했다. soak 통과(고정 상태): 쉬는 동안 사설 메모리 2,500 KB·CPU 0.099%, 작업 중 CPU 0.44%, 식는 동안 CPU 0.299%, 작업 중 사설 메모리 증가 56 KB, GDI 0. 걷기를 켠 상태의 soak는 아직 없다.

## W3 가방, 도구, 상점, 지닌 물건, 기술머신

화면 목록(macOS 원본): 가방 `HGSSItemBrowser` 가방 모드와 도구 메뉴 `HGSSBagItemMenu`, 회복 도구 사용 `RecoveryItemPanel`, 상점 `HGSSShopScreen`, 지닌 물건 `HeldItemPanel`, 기술머신 `MachineTeachingPanel`, 진화의 돌 `EvolutionStonePanel`, 버리기·이동.

- [x] 가방 `ui/bag.rs`: 주머니 다섯 개(상처약·볼·기술머신·나무열매·도구) 아이콘, 칸 여섯 개(2×3)와 빈 칸 점선, 쪽 화살표와 "n / m", 돌아가기, 도구 메뉴 화면("{도구}을/를 어떻게 할까요?" 창, 도구 판, 설명, 사용한다·버린다·건네준다·이동·그만둔다). 키는 macOS `moveBagSelection`처럼 맨 윗줄 ↑로 주머니, 맨 아랫줄 ↓로 쪽 화살표, 그다음 돌아가기로 가고, Tab·Shift+Tab으로 주머니를 넘긴다. 도구 메뉴 커서는 원작 `sContextMenuDPadDestinations`를 따른다.
  - 데이터: `data/items-v1.json`은 macOS `InventoryItem.allCases` 109개를 한국어·영어로 내보낸 것이다(이름, 설명, 주머니, 기술머신 기술·타입·번호, 회복량, 버릴 수 있는지·지닐 수 있는지). macOS 테스트에서 `L10n.with(.english)`로 두 언어를 뽑아 만들었다. `items.rs`는 macOS `Inventory`(개수 99 상한, 최근 얻은 도구 먼저, 이동한 순서 유지)를 옮겼다.
  - 세이브: `GameSave.inventory`를 더했다. 이전 세이브는 macOS 시작 도구(몬스터볼 5, 상처약 2, PP에이드 1)로 읽는다.
  - 그림: `HGSSBagArtwork`(주머니·메뉴 버튼·기술머신 원반)와 `ItemSprites`를 `make windows-build`가 복사한다. macOS도 마스터볼 그림이 없어 아이콘을 그리지 않는다. 원반 그림이 없는 기술머신의 `drawnDisc`는 그런 기술머신을 얻을 수 있을 때 옮긴다.
  - 대조(`bag_matches_the_macos_render`, 상처약·볼·빈 기술머신 주머니, 도구 메뉴): 허용치 24 밖 64개 이하로 통과.
  - 사용(회복 도구)·건네주기·버리기·이동은 아래 항목에서 연결했다. 기술머신·진화의 돌·영양제 사용은 아직 메뉴만 닫는다.
  - VM 확인(2026-12-13): `functional-check.ps1` 71개 통과(가방 응답, 도구 메뉴, Tab으로 볼 주머니, Esc로 메인 메뉴 복귀). soak 통과: 쉬는 동안 사설 메모리 2,480 KB·CPU 0%, 작업 중 CPU 0.558%, 식는 동안 CPU 0%, 작업 중 사설 메모리 증가 0 KB, GDI 0.
- [x] 회복 도구 사용 `RecoveryItemPanel`(필드): 가방에서 상처약·PP 도구의 사용한다를 고르면 파티 그리드가 열린다. 효과가 없는 포켓몬 카드는 흐리게, 빈 칸은 비워 두고, 프롬프트 줄은 그리드(304pt) 아래 12pt에 놓인다. 포켓몬 → (PP 도구면 기술 목록 "기술  PP/최대") → 앱의 예/아니요("{포켓몬}에게 {도구}을/를 사용하겠습니까?") → HP는 25ms씩 24단계, PP는 한 프레임에 1씩 오른 뒤 결과 문구(▼)가 나오고, 다음 입력에 가방으로 돌아간다. 효과 없는 기술은 "사용해도 효과가 없습니다."를 프롬프트에 띄운다.
  - 규칙 `recovery.rs`: macOS `localRecoveryReason`·`applyRecoveryItem`·`fieldUseMessage`(HGSS `PartyMenu_GetItemUseMessage`)를 옮겼다. 회복량·기절 회복(기력의조각 절반, 부활초 전부)·PP 회복·상태 회복과 그 문구가 같다. 포인트업과 비타민은 배지 3~4개부터 팔아 W6 전에는 얻을 수 없으므로, PP 증가 횟수·노력치와 함께 W6에서 옮긴다.
  - 저장: 사용은 앱의 `use_item`이 세이브의 파티와 가방을 바꾸고 묶음 저장 타이머로 저장한다. macOS는 PP 도구를 숫자 상승 뒤 다음 입력에 확정하지만, Windows는 예를 누를 때 확정한다(배틀·온라인 확인이 없어 보이는 차이는 없다).
  - 대조(`recovery_matches_the_macos_render`, 상처약 선택·예/아니요·결과, PP에이드 기술 목록·예/아니요·결과): 허용치 24 밖 64개 이하로 통과. macOS 참조는 `WindowsReferenceExport.w3`에서 가짜 스토어가 실제 로컬 규칙으로 도구를 쓰게 해 만들었다. 메뉴 창 `width`는 버튼 너비이고 창은 좌우 8pt씩 더 넓다는 점을 이때 맞췄다.
  - VM 확인(2026-12-13): `functional-check.ps1` 73개 통과(회복 화면 응답, HP가 가득 찬 카드는 고를 수 없음, PP에이드 기술 목록, Esc로 가방 복귀). VM 세이브는 HP가 가득 차 실제 사용은 단위 테스트(`recovery::tests`, `ui::recovery::tests`)로만 확인했다. soak 통과: 쉬는 동안 사설 메모리 2,516 KB·CPU 0%, 작업 중 CPU 0.521%, 작업 중 사설 메모리 증가 12 KB, GDI 0.
- [x] 상점 `HGSSShopScreen`과 돈: macOS처럼 라운지에서만 연다. 아래 라운지 항목의 상점(`shop.rs`, `ui/shop.rs`)에서 옮겼다.
- [x] 지닌 물건 `HeldItemPanel`: 가방의 건네준다 → 파티 그리드("어느 포켓몬에게 지니게 할까요?", 프롬프트 줄은 328pt 그리드 아래 6pt) → 지닌 것이 없으면 바로 주고, 있으면 "…은/는 이미 …을/를 지니고 있다."(▼) → "지닌 도구를 바꿀까요?" 예/아니요(오른쪽, 대화창 위 8pt) → 결과(▼) → 가방. 파티 메뉴의 도구는 지니게 하다·맡다·그만두기 하위 메뉴를 열고, 지니게 하다는 가방을 "바로 건네기" 모드로 열어(도구 메뉴 없이 Enter로 건넴) 끝나면 파티로 돌아온다. 맡다는 결과를 프롬프트 줄에 띄우고 다음 키에 지운다(`partyNotice`).
  - 규칙: macOS `giveItem`·`takeItem`·`returnHeldItem`(HGSS party GIVE/TAKE)을 `items.rs`에 옮겼다. 지닌 도구는 가방으로 돌아가며, 가방이 99개면 "가방이 가득 찼다."로 거절한다. 세이브의 `held_item`은 macOS처럼 배틀 엔진 id(`heldID`)다.
  - 대조(`held_items_match_the_macos_render`, 파티 선택·준 결과·이미 지님·바꿀까요·바꾼 결과·도구 하위 메뉴·맡다 알림): 허용치 24 밖 64개 이하로 통과. 참조는 `WindowsReferenceExport.w3held`.
  - VM 확인(2026-12-13): `functional-check.ps1` 75개 통과(상처약 건네주기, 파티 도구 메뉴, 맡다 알림, 복귀). soak 통과: 쉬는 동안 사설 메모리 2,512 KB·CPU 0%, 작업 중 CPU 0.625%, 작업 중 사설 메모리 증가 76 KB, GDI 0.
- [x] 기술머신 `MachineTeachingPanel`, 진화의 돌 `EvolutionStonePanel`(`ui/machine.rs`): 기술머신 주머니의 사용한다는 가방 대화창에 기동 문구 세 쪽("기술머신을 기동했다." → "…이/가\n기록되어 있었다." → "…을/를\n포켓몬에게 가르치겠습니까?" 예/아니요, Esc는 아니요)을 띄운다. 예면 파티 카드가 HP 대신 "배울 수 있다!/배울 수 없다!/이미 배웠다"를 보이는 `-compat` 카드로 바뀐다("어느 포켓몬에게 가르칠까?"). 빈 칸이 있으면 바로 배우고, 네 개를 알면 기존 학습 창(잊을 기술 고르기)을 거친다. 맞지 않으면 "…과/와 …은/는\n맞지 않는다!" → "…은/는 배울 수 없다!", 이미 알면 "…은/는 이미\n…을/를 알고 있다!"를 띄운다. 배우면 영수증("1, 2, … 짠!" 등) 뒤 가방으로 돌아간다. 진화의 돌(도구 주머니)은 "어느 포켓몬에게 사용할까요?"와 "사용할 수 있다!/사용할 수 없다!" 카드를 보이고, 맞지 않으면 "사용해도 효과가 없다!" 뒤 가방으로, 맞으면 기존 진화 장면을 취소 없이(Ctrl+C 단추 없음, `allowsCancel: false`) 재생하고 축하 프레임에서 돌을 쓴다.
  - 규칙: `adventure::machine_status`·`teach_machine`(macOS `MachineLearning.status`·`teachMachine`: 호환표, 이미 앎, 로컬 규칙이 있는 기술만, 기술머신은 쓰면 없어지고 비전머신은 남음, 비전 기술은 잊을 수 없음), `adventure::stone_target`·`use_stone`(`stoneEvolutions` 표, 대기 중인 진화가 있으면 불가, 진화를 받아들인 것처럼 처리한 뒤 돌 1개 사용). 호환표는 `gen-battle-data.py`가 macOS `local-hgss-machine-compatibility.json`을 `battle-v1.json`의 `machines`로 옮긴다(기술 100개, 약 18 KB 증가). 돌 진화표는 macOS와 같은 5줄 상수다.
  - 대조: `the_machine_party_matches_the_macos_render`(`WindowsReferenceExport.w3machine`), `the_stone_party_matches_the_macos_render`(`w3stone`). 두 렌더 모두 프롬프트 바 둘레(y 328 이후)의 노란 띠는 떠올리기와 같은 이유로 비교에서 뺐다. 가방 기동 대화창은 버리기 확인과 같은 그리기(`field::choices`·`continue_window`)라 VM 스크린샷으로 확인했다. 규칙 테스트 `a_machine_teaches_a_compatible_pokemon_and_is_used_up`, `a_moon_stone_evolves_only_the_pokemon_it_fits`, 흐름 테스트 `a_compatible_member_learns_and_the_others_explain_why_not`, `a_stone_evolves_an_able_member_and_explains_an_unable_one`.
  - VM 확인(2026-12-13): `functional-check.ps1` 20단계(세이브에 TM35 → 기동 세 쪽 → 파티 → 대표가 화염방사를 첫 칸에 배움, TM35 0개)와 21단계(둘째를 삐삐로 키우고 달의돌 → 대표는 "사용해도 효과가 없다!" → 삐삐가 픽시로 진화, 돌 0개) 포함 116 PASS, FAIL 0. 스크린샷 28a–28e, 29a–29d.
  - 남은 차이: 돌 진화를 세이브가 거절하면 macOS는 "진화를 저장하지 못했어요…" 문구를 띄우지만 Windows는 장면만 닫는다(`ponytail:` 표시). 기술머신을 얻는 상점·체육관은 W6에서 옮긴다.
  - 기술머신·돌 빌드 soak(2026-12-13): 쉬는 중 사설 메모리 2,628 KB, CPU 쉬는 중 0%·작업 중 0.482%·식힘 0%, 작업 중 사설 메모리 증가 88 KB, GDI 0, 핸들 162→164→164. PASS.
- 파티 순서 빌드 soak(2026-12-13): 쉬는 중 CPU 0%, 작업 중 0.536%, 작업 중 private 증가 −8 KB, GDI 0. PASS.
- [x] 버리기(개수 선택)와 이동: macOS `tossScreen`(원작 `BAG_BG_LAYOUT_TRASH`)처럼 도구 판 아래에 "× 001" 상자와 자릿수 화살표(최대 개수가 10·100 미만이면 그 자리 화살표를 숨김), 버린다·그만둔다 단추를 그린다. ↑↓는 1씩 돌고 ←→는 10씩 끝에서 멈춘다(`step`), 화살표 클릭은 끝에서 돈다(`tap`). 하나뿐이면 바로 "…을/를 n개\n버려도 괜찮습니까?"와 예/아니요(대화창 위 8pt, 오른쪽 8pt)로 가고, 예면 "…을/를 n개 버렸다."(▼) 뒤 가방에서 뺀다. 이동은 `moveTargetSlot`처럼 다른 도구 칸을 이름판으로 줄이고 둥근 커서를 띄우며, 주머니 아이콘 자리에 "…을/를 어디로 옮길까요?"를 덮고 빈 칸은 비운다. Enter는 커서 자리에 넣고(`moveBagItem`), Esc는 원래 쪽으로 돌아간다.
  - 대조(`bag_toss_and_move_match_the_macos_render`, 이동 시작·대상·개수 1·개수 2·확인·결과): 허용치 24 밖 64개 이하로 통과. 참조는 `WindowsReferenceExport.w3toss`.
  - VM 확인(2026-12-13): `functional-check.ps1` 77개 통과(상처약을 PP에이드 뒤로 옮기고 커서가 따라감, 버린다 개수 화면, 아니요로 유지). soak 통과: 쉬는 동안 사설 메모리 2,524 KB·CPU 0.1%, 작업 중 CPU 0.65%, 작업 중 사설 메모리 증가 64 KB, GDI 0.
  - 빌드 메모: 같은 시간에 전투 도메인 이식이 `src/battle/`을 고치는 중이라, 이 항목의 검사는 `battle`을 빈 모듈로 둔 작업 트리 사본에서 돌렸다. 전투 이식이 끝난 뒤(2026-12-13) 전체 트리에서 `make windows-check`가 통과했다.

## W4~W7

스펙의 단계 목록을 따른다. 각 단계를 시작할 때 이 문서에 화면 목록을 적는다.

### W4 야생 배틀

- [x] 전투 도메인: macOS `TrainerGame` 야생 배틀 규칙(조우 생성·공격·도망·포획·도구·교체·경험치)을 `src/battle/`에 옮겼다. 체육관·트레이너 배틀, 통신 배틀, PC 박스, 배틀 뒤 진화 질문과 별명 제안은 W5·W6에서 옮긴다.
- [x] 세이브 모델(결정, 2026-12-13): 조우 상태는 `GameSave.encounter`(`adventure::Encounter`: 게이지, 대기 중인 야생 포켓몬, 잡은 수, 배지, 파티가 가득 찼을 때 맡긴 포켓몬)에 두고, 배틀을 할 때만 `adventure::trainer`로 `battle::Trainer`를 만들었다가 `store`로 되돌린다. 대표 포켓몬의 성장은 `save.pet`이 그대로 정본이고, 둘째부터는 `PartyPokemon.growth`에 둔다. Windows 세이브는 아직 배포하지 않아 이전 판 변환은 없다.
- [x] 조우 게이지: macOS `applyTokens`처럼 토큰 100개가 1크레딧이고, 400크레딧이 차고 지난 조우에서 180초가 지나면 야생 포켓몬이 나온다(`Encounter::credit_tokens`·`create_encounter`). 대기 중인 야생 포켓몬이 있으면 게이지를 비운다. 특성 발광·악취의 두 배·절반은 세이브에 특성 id가 생길 때 넣는다(`ponytail:` 표시).
- [x] 대기 필드 `HGSSEncounterField`(`WildWaitScene`·`WildWaitSky`): 시간대 하늘(낮·노을·밤·새벽 혼합), 산·구름·별·풀숲, 대표 포켓몬, HUD 게이지, 파티 6칸과 돌아가기, 야생 포켓몬이 기다리면 "!"와 대표 카드·배틀하기/나중에. 메인 메뉴의 배틀에서 열리고, 보이는 동안만 15fps `SetCoalescableTimer`로 그린다. 파티 칸 Enter는 그 포켓몬 메뉴를 연 파티 화면(`openWaitingPartyMenu`), 돌아가기·나중에·Esc는 메인 메뉴다.
  - 대조(`the_waiting_field_matches_the_macos_render`, 낮·밤·노을·질문): 허용치 24 밖 64개 이하로 통과. 참조는 `WindowsReferenceExport.w4field`. 질문 카드의 ♂는 macOS가 Galmuri11 Bold에 없는 글리프를 Core Text 대체 글꼴로 그려 폭이 달라서, 그 글자와 뒤따르는 ★ 영역만 비교에서 뺐다.
  - 성능: 처음 붙였을 때 VM에서 대기 필드가 코어의 72%를 썼다. 원인은 공용 `Canvas::fill_rings`가 교차 구간마다 가로 전체 서브픽셀을 훑은 것이라, 구간 끝만 정확히 찾고 픽셀 단위로 개수를 더하게 고쳤다(옛 구현과 무작위 다각형 300개에서 비트 단위로 같음을 확인). k=2 한 프레임이 26ms에서 5.6ms로 줄었고, 다른 화면도 같은 함수를 쓰므로 함께 빨라진다.
  - 배틀하기는 아래 배틀 화면을 연다.
- [x] 배틀 화면(`ui/battle.rs`, macOS `HGSSBattleScene`·`HGSSBattleCommandPanel`): 위 화면은 배경(512×256 지도의 왼쪽 위 256×192를 2배), 등·앞 그림(메타데이터 y 오프셋, 앞 그림 그림자), 양쪽 HUD(이름·성별·레벨·HP 막대·상태·플레이어 HP 숫자와 경험치 레일), 대화 창이고, 아래 화면은 싸운다·가방·도망·포켓몬과 기술 4칸·취소다.
  - 대조(`the_wild_battle_matches_the_macos_render`, 6장: 메인·기술·대기, HP 13/20·26/26·5/26+독): 허용치 24 밖 64개 이하로 통과. 참조는 `WindowsReferenceExport.w4battle`.
- [x] 패널 연결(`app/fight.rs`): 배틀이 시작되면 패널이 위아래 두 화면(512×768)으로 커진다. 명령마다 `adventure::command`가 세이브에서 배틀을 돌리고, 결과 페이지를 한 장씩 보여 준다(Enter 또는 1.2초, 텍스트가 있을 때만 타이머). 싸운다→기술→`Fight`, 도망→결과 문장 뒤 메인 메뉴, 가방→상처약·몬스터볼 주머니만 보이는 가방(`battleInventory`)에서 볼을 고르면 바로 던진다. 배틀 그림(`HGSSPokemonEntry`·`HGSSBattlefieldArtwork`·`HGSSBattlePartyArtwork`·`HGSSPictureEffects`·메타데이터)은 작업 스레드가 읽고, `make windows-build`가 dist에 복사한다. 진행 중인 배틀은 세이브에 남아 패널을 다시 열고 배틀을 고르면 이어진다.
  - 결정: 페이지 재생은 기본 1.2초다. 연출이 있는 페이지는 W7에서 그 길이에 맞췄다.
- [x] 배틀 중 포켓몬(`ui/battle_party.rs`, macOS `HGSSGymPartyPicker`·`HGSSBattleSelectPokemonScreen`): 아래 화면에 "포켓몬을 선택해 주십시오", 파티 카드(기절은 반투명), 안내 문구와 취소·도망. 카드를 고르면 교체한다·능력치를 본다·기술을 본다·돌아가기 화면이 열리고, 교체한다는 기절했거나 이미 나가 있으면 원작 문구로 거절하고 아니면 `Switch`를 보낸다. 대표가 기절해 교대를 기다리면(`awaitsPlayerSwitch`) 취소 없이 강제로 열린다. 명령마다 파티 카드의 HP·레벨을 세이브 결과로 갱신한다.
  - 대조(`the_battle_party_matches_the_macos_render`, 5장: 고르기·취소·강제·교체한다·거절): 통과. 참조는 `WindowsReferenceExport.w4party`. 파티 아이콘 흔들림과 교체한다 커서의 맥박은 macOS에서 시간에 따라 움직여서, 캡처에 찍힌 위상(아이콘 아래, 커서 1픽셀 바깥)으로 맞췄다.
  - 능력치를 본다·기술을 본다는 기존 요약 화면(`summary.rs`)을 아래 화면에 그 페이지로 열고, 돌아가기는 교체한다 화면으로 돌아간다(대표로 고르기는 배틀 중 숨김).
  - 커서 맥박과 아이콘 흔들림: 아래 "배틀 교체 화면의 움직임"에서 옮겼다.
- [x] 배틀 중 상처약(macOS `battleInventory` → `recoverySelection` → `useRecovery`): 가방에서 상처약을 고르면 기존 회복 화면이 아래 화면에 열리고, 대상을 고르면 회복 화면을 닫고 `adventure::Command::UseItem`(macOS `useItem(_:on:moveSlot:)`)으로 배틀 턴을 쓴다. 회복 화면이 읽는 HP·PP는 명령마다 세이브 결과로 갱신한다. 테스트 `medicine_in_battle_heals_and_takes_the_item`.
- [x] 레벨 업 능력치 창(macOS `HGSSLevelUpStats`): 배틀 단계의 `level_up`(증가량 또는 합계)이 있는 페이지에서 위 화면 오른쪽(256, 96)에 6줄 창을 띄운다. 숫자는 `.monospacedDigit()`처럼 "0" 폭 칸에 가운데 맞춘다. 대조 `the_level_up_window_matches_the_macos_render`(증가량·합계) 통과, 참조 `WindowsReferenceExport.w4levelup`. 벤치에 있던 포켓몬의 이름표(아이콘·이름·Lv)는 교체 뒤 경험치 분배와 함께 넣는다.
- [x] 두 화면 패널 크기(macOS `HGSSBattlePanelMetrics.scale` 0.5와 `PetDisplayPreferences.zoomLimits`): 배틀이면 기본 배율을 0.625에서 0.5로 낮추고, 확대 범위를 두 화면 높이(816)로 다시 계산한다. VM(1024×768)에서 816 높이 패널이 화면 아래로 잘리던 것을 고쳤다. 위치·크기 조절·히트 테스트도 같은 값을 쓴다.
- [x] 프레임 비용: 대기 필드가 VM에서 코어의 21.9%를 썼다. 한 프레임을 재 보니 필드 1.9ms, 창 틀 3.2ms, 내용 마스크 1.0ms, 합성 0.4ms(맥, k=1)라서, 배율·두 화면 여부·제목 줄 버튼 상태가 같으면 창 틀과 마스크를 재사용하게 했다(`Panel.chrome`, 패널을 닫으면 해제). 측정 테스트 `field_frame_cost`(무시 표시, 수동 실행).
- [x] 기절·패배 뒤 회복 장면(`HGSSDefeatScene`): 단계가 rescue·rescueExit·recovered인 페이지는 두 화면 대신 흰 위 화면(가운데 맞춘 문장, ▼)과 검은 아래 화면을 그린다. 대조 `the_defeat_scene_matches_the_macos_render`(2장) 통과, 참조 `WindowsReferenceExport.w4defeat`.
- [x] 시간에 따라 움직이는 배틀 연출은 W7에서 옮겼다(아래 W7 항목). 교체 커서 맥박과 파티 아이콘 흔들림은 W7의 남은 항목이다.
- [x] 패널이 파티 전체를 읽는다: 둘째부터는 `PartyPokemon.growth`의 종·레벨·경험치로 파티 화면·요약·대기 필드에 보인다. 패널을 연 동안 잡은 포켓몬은 패널을 다시 열면 보인다(`ponytail:` 수준의 제약으로 기록).
- [x] W4 VM 확인(2026-12-13, Windows 11 ARM64 26300 한국어): `functional-check.ps1` 81개 통과. 대기 필드 CPU 12.5%(창 틀 재사용 전 21.9%), 걷기 CPU 0.313%, 배틀 패널 높이 408(두 화면 배율로 줄어든 크기, 그래서 검사는 높이 대신 세로·가로 비율 1.3 초과를 본다), 끝 상태 사설 메모리 3,688 KB·GDI 9. soak 통과: 쉬는 동안 사설 메모리 2,608 KB·CPU 0.15%, 작업 중 CPU 0.561%·사설 메모리 증가 4 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 162→164.

### W5 기술 습득, 별명, 진화, 떠올리기

- [x] 기술 습득 `MoveLearningPanel`(`ui/learn.rs`): 초대("…은/는 새로 …을/를 배우고 싶다!") → 기술이 4개 미만이면 바로 배우고, 4개면 "새로운 기술을 배우겠습니까?" 예/아니요 → 바꿀 기술 화면(`summary-learn-moves`, 행 4개와 새 기술 행, 타입 배지·PP·코랄 모서리, 오른쪽 설명 창의 분류 그림·위력·명중·설명, 비전 기술은 "잊을 수 없는 비전 기술") → 잊을지 확인 → 결과 문구(`MoveLearningReceipt`: "1, 2, ... 짠!", "…은/는 …을/를 잊었다!", "그리고...", "…배웠다!"). 포기는 "…을/를 배우는 것을 포기하겠습니까?"를 거친다. 규칙은 `PartyPokemon::choose_move`(macOS `chooseLocalMove`)와 `can_forget`(비전 머신 기술은 못 잊음)이다.
  - 필드: 파티 화면이 아무것도 덮지 않은 채 보일 때 대기 기술이 있는 첫 포켓몬에게 연다(`learningPanelPokemon`). Esc로 미루면 패널을 다시 열 때까지 묻지 않는다(`deferredLearningID`).
  - 배틀: 야생 포켓몬이 쓰러진 명령 안에서 배틀이 끝나므로(macOS `chooseLocalMove`는 `battle == nil`일 때 허용) 페이지에 `learning`이 있으면 그 자리에서 판을 연다. 바꿀 기술 화면이면 위 화면에 `replacementPokemonInfo`(HP·능력치·특성·지닌 물건·앞모습)를 그린다. 결과 문구는 현재 페이지 자리에 끼우고 남은 페이지는 뒤에 잇는다.
  - 데이터: 기술 설명·명중은 macOS `MoveInformation.catalog`에서 내보낸 `data/moves-v1.json`(387개, 94 KB)이다. 행 데이터는 패널을 열 때 작업 스레드가 만들고, 배틀에서는 습득 제안이 있는 명령 뒤 한 번만 UI 스레드에서 만든다(배틀 명령 자체가 이미 UI 스레드에서 전투 데이터를 읽는다).
  - 결정: Windows 요약의 특성 설명은 "（효과 미지원）"을 붙이지 않는다. 바꿀 기술 화면의 지닌 물건은 `items::held` 이름을 쓴다.
  - 대조: `move_learning_matches_the_macos_render`(초대·4개 가득·제안·바꿀 기술·새 기술 커서·잊기 확인·포기 확인 7장), `move_learning_in_battle_matches_the_macos_render`(512×768). 참조 `WindowsReferenceExport.w5learn`. macOS `ImageRenderer`가 그리지 못하는 `ScrollView` 설명 칸은 참조 픽셀로 채우거나 비교에서 뺐다.
  - VM 확인(2026-12-13): `functional-check.ps1` 85개 통과. 12단계에서 레벨 업으로 생긴 대기 기술(불꽃세례·연막)에 대해 초대 → 예/아니요 → "파이리는 불꽃세례를 배웠다!"가 나오고, 세이브에 불꽃세례가 들어가고 연막은 대기로 남았다. 앱 테스트(VM) `an_offered_move_gives_way_to_its_receipt` 통과. 대기 필드 CPU 11.5%, 끝 상태 사설 메모리 3,708 KB·GDI 9.
- [x] 별명 제안(`HGSSNicknameQuestion` → 두 화면 `HGSSNamingScreen`, `app/nickname.rs`): 포획하면 세이브에 `encounter.nickname_offer`(macOS `nicknameOfferID`)를 남기고, 배틀이 끝나 대기 필드로 돌아갈 때(또는 다음에 배틀을 열 때) 질문을 두 화면에 띄운다. 위 화면은 `battlefield-general-0-intro` 배경과 잡은 포켓몬(펫 스프라이트 첫 프레임을 160 상자에 맞춘 뒤 `EvolutionSpriteSizing` 축척), 대화 "…에게 이름을 붙이겠습니까?"이고, 아래 화면은 명령 배경과 예·아니요(파란 명령 버튼, Bold 32)다. ↑↓·마우스 올리기로 커서, Enter·클릭으로 답, Esc는 아니요다. 검은색에서 16프레임 동안 밝아지고, 예는 다시 어두워진 뒤 이름 입력을 연다(애니메이션 끄기면 바로).
  - 이름 입력은 위 화면에 `naming-top`과 "…의 이름은?", 아래 화면에 기존 입력판을 그린다. 패널은 IME를 떼고(`ImmAssociateContext`) 한/영 키로 입력 방식을 바꾼다(첫 실행 화면과 같은 방식). 확정하면 `renamePokemon`(`PokemonNickname.normalized`: 앞뒤 공백 제거, 10자, 비었거나 어느 언어든 종 이름이면 별명 없음), 취소·아니요는 `dismissNicknameOffer`다. 대표 포켓몬 이름이 바뀌면 펫 이름표를 작업 스레드에서 다시 만든다.
  - 그림(이름 입력 폴더 전체, 배경, 펫 스프라이트, 메뉴 아이콘)은 질문을 열 때 작업 스레드가 읽는다. 저장된 제안을 다시 계산할 때만 UI 스레드에서 전투 데이터를 읽는다(배틀 명령과 같은 경로).
  - 결정: macOS는 이름을 저장하지 못하면 경고음을 내지만, Windows는 그 경우(포켓몬이 없거나 배틀 중) 화면을 그대로 둔다. 경고음 하나 때문에 windows-sys 기능을 늘리지 않았다(`ponytail:` 표시).
  - 대조: `the_nickname_question_matches_the_macos_render`(커서 2장), `the_nickname_naming_matches_the_macos_render`(512×768). 참조 `WindowsReferenceExport.w5nickname`. 규칙 테스트 `a_nickname_is_trimmed_cut_and_never_the_species_name`, `a_capture_round_trips_through_the_save`(제안·이름·초기화), 앱 테스트 `yes_fades_out_then_names_and_no_dismisses`, 축척 `a_species_never_outgrows_its_evolution`.
  - VM 확인(2026-12-13): `functional-check.ps1` 16단계(세이브에 제안을 넣고 다시 실행 → 배틀 → 질문 두 화면 → 예 → ㄱㅏ 입력 → Enter → 세이브에 별명 "가", 제안 비움) 통과. 같은 실행에서 펫 우클릭 메뉴의 첫 ↓가 한 번 사라져 "미니 펫" 2개가 실패했고, 메뉴가 뜬 뒤 200ms를 기다리게 스크립트를 고쳤다. soak 통과: 쉬는 동안 사설 메모리 2,668 KB·CPU 0%, 작업 중 CPU 0.512%·사설 메모리 증가 36 KB·GDI 0, 핸들 162→166→162.
  - 남은 차이: 패널을 연 동안 바꾼 별명은 패널의 파티 카드·대기 필드 카드에 다음에 패널을 열 때 보인다(패널이 열 때 파티를 읽는 기존 구조).
- [x] 진화(`HGSSEvolutionScreen`, `ui/evolution.rs`·`app/evolve.rs`): 레벨이 오른 파티 포켓몬은 `KantoSpecies.evolution`(카탈로그에 추가, `gen-catalog.py`) 최소 레벨에 닿으면 `pendingEvolution`을 남긴다(배틀 명령 뒤 `check_evolutions`, 토큰 레벨업 뒤 `on_usage`). 패널을 열 때나 주 메뉴·대기 필드에 아무것도 떠 있지 않을 때(`dueEvolutionID`) 장면이 30 Hz 타이머로 재생된다(움직이는 동안만 켠다). 여는 장면 뒤 Enter·클릭으로 시작하고, 새 모습이 드러나는 축하 프레임에서 `acceptEvolution`(종 변경, HP는 최대 HP 증가분만큼, 도감 등록)을 저장한다. 끝난 장면에서 새 기술이 있으면 장면 위에 습득 창을 띄우고, 모두 끝나면 닫는다.
  - 취소: "진화 취소 Ctrl+C" 버튼(macOS ⌘C)과 Ctrl+C는 두 모습이 번갈아 보이는 동안만 받는다. 멈추면 "어라…? …의 변화가 멈췄다!" 뒤 `evolutionStoppedAt`에 레벨을 남겨 다음 레벨업에 다시 묻는다. 패널을 닫으면 끝나지 않은 장면은 아무것도 정하지 않고 다음에 다시 재생된다(`postponeEvolution`).
  - 대표 포켓몬이 진화하면 펫 그림·미니 아이콘·이름표를 작업 스레드가 새 종으로 다시 읽고 `WM_APP_PET_ART`로 넘긴다(시작할 때도 같은 `pet_art`를 쓴다. 이제 스타터 세 종 표가 아니라 카탈로그로 찾는다).
  - 그림: `HGSSEvolutionArtwork`(배경·메시지 창·매니페스트, `make windows-build`가 복사)와 `HGSSPokemonEntry` 정면 시트 첫 포즈(80×80)를 작업 스레드가 읽는다.
  - 대조: `the_evolution_scene_matches_the_macos_render`(여는 장면, 기다림, 되돌림, 멈춤, 512×384, 참조 `WindowsReferenceExport.w5evolution`; 소용돌이 프레임은 macOS 참조에 포켓몬 그림이 없어 제외). 타임라인 상수(소용돌이 201, 마무리 72프레임)는 같은 내보내기의 `evolution.json`에서 가져왔다. 규칙 테스트 `a_level_evolution_waits_until_accepted_or_stopped`, `a_waiting_evolution_is_accepted_or_stopped`, `the_scene_runs_through_its_states`, 앱 테스트 `the_scene_waits_commits_then_closes`, `ctrl_c_stops_it_before_the_flash`(VM에서 앱 테스트 6개 통과).
  - VM 확인(2026-12-13): `functional-check.ps1` 17단계(세이브에 `pending_evolution`을 넣고 다시 실행 → 패널을 열자마자 장면 → Enter → 축하 → 세이브 종 Charmeleon, 펫 그림 리자드) 포함 95 PASS, FAIL 0. 스크린샷 25a–25e. soak 통과: 쉬는 동안 사설 메모리 2,608 KB·CPU 0.049%, 작업 중 CPU 0.508%·사설 메모리 증가 20 KB·GDI 0, 핸들 162→164→165.
  - VM 환경 메모: 첫 두 실행은 테스트 중 탐색기 재시작 뒤 바탕화면 Spotlight 아이콘이 눌려 Edge 창이 키를 가져가 실패했다. Edge가 결과 파일 핸들을 물려받아 잠그기도 해서, VM 실행 도우미가 매번 새 출력 파일을 쓰게 하고 시험 계정의 Spotlight 아이콘을 숨긴 뒤 다시 실행했다. 앱 결함은 아니다.
  - 남은 차이: 입자 효과(`HGSSEvolutionEffects`)와 정면 애니메이션은 W7에서 그린다. macOS는 배틀 레벨업을 하나씩 처리하지만 Windows는 레벨이 한 번에 오르므로, 진화 레벨을 지난 뒤의 옛 종 기술도 대기열에 남는다. 스크립트의 끝 장면 대기를 12초로 늘린 뒤 다음 실행에서 축하 메시지와 장면 뒤 기술 습득("가는 새로 연막을 배우고 싶다!")까지 찍혔다.
- [x] 기술 떠올리기(`MoveRelearnerPanel`, 하트비늘, `ui/relearner.rs`): 가방 도구 주머니의 하트비늘 "사용한다"가 두 화면을 연다. 위 화면은 `relearner-top`과 포켓몬 이름·레벨·배운 기술 4칸, 아래 화면은 파티 카드(떠올릴 기술이 없으면 0.55로 흐림, 고르면 "미안하구나... 그 포켓몬이 떠올릴 수 있는 기술은 없는 것 같구나.")에서 기술 목록(타입·PP, 분류·위력·명중·설명, ↑↓ 4줄 스크롤, 마지막 줄 아래 ↓는 떠올리기·돌아가기 칸)으로 간다. 기술을 고르면 기존 기술 습득 창을 떠올리기 문구로 열고, 배우면 영수증 끝 줄이 "…은/는\n잊고 있던 …을/를 떠올렸다!"다. 돌아가기·Esc는 가방으로 돌아간다(macOS 사용자 결정 2026-12-03).
  - 규칙: `adventure::relearnable`(현재 종의 현재 레벨 이하 레벨업 기술, 배운 것·중복 제외, 20개 제한 없음)과 `adventure::relearn`(하트비늘 1개, 최대 PP, 4개면 잊을 수 있는 칸만, 대기 중인 같은 기술은 처리됨으로 옮김). 아이템 아이디는 `heartScale`이다(`heart-scale`은 스프라이트 이름).
  - 공용 변경: `party::Overlay`에 흐림 정도(`dim`)와 프롬프트 바 아래까지 배경을 그리는 `full_background`를 더했다. `starter::species_name`은 스타터 세 종 밖의 종(진화·포획)을 카탈로그의 한국어 이름으로 보여 준다(파티 카드에 리자드가 영어로 나오던 문제).
  - 대조: `the_move_relearner_matches_the_macos_render`(파티 페이지·기술 페이지, 512×768, 참조 `WindowsReferenceExport.w5relearner`; macOS 참조 사본에서만 패널의 시작 단계를 주입했다). macOS 렌더는 파티 페이지 프롬프트 바 둘레(y 712 이후)를 실제 패널에 없는 불투명한 노란색으로 채워서 그 띠는 비교에서 뺐고, 바 자체는 나란히 놓고 확인했다. 설명 줄 간격은 `hgssDialogue`의 `lineSpacing(HGSS.ds(2))`(4포인트), 오른쪽 정렬 값은 1포인트 안쪽으로 맞췄다. 규칙 테스트 `a_heart_scale_remembers_one_forgotten_move`(macOS와 같은 목록 82·184·424·163), 흐름 테스트 `the_flow_picks_a_pokemon_then_a_move_and_closes_with_esc`.
  - VM 확인(2026-12-13): `functional-check.ps1` 18단계(세이브에 하트비늘을 넣고 다시 실행 → 가방 도구 주머니 → 사용한다 → 두 화면 → 대표 포켓몬 → 연막 → 예 → 세이브에 기술 10·45·52·108, 하트비늘 0) 포함 100 PASS, FAIL 0. 스크린샷 26a–26f.
  - 스크립트 보강: 진화한 리자드는 스프라이트 가운데가 투명해서 클릭이 바탕화면으로 통과한다. `Click-Pet`은 가운데가 펫 창이 아니면 `WindowFromPoint`로 그림 위의 첫 점을 찾는다. 탐색기 재시작 직후 첫 우클릭이 사라지면 `Pet-Menu`가 한 번 더 누른다. 시험 VM에서는 강제 종료된 Edge가 스스로 다시 떠서 키를 가져가 Edge 정책(시작 부스트·백그라운드 실행 끔)을 넣었다.
  - 남은 차이: 위 화면의 포켓몬 정면 그림(`portrait`)은 아직 그리지 않는다(macOS 참조 렌더에도 없다). 파티 카드의 메뉴 아이콘은 그린다.
- [x] 파티 순서·대표·이름(`PetView+Party`, `HGSSPartyCard.isSwapSource`): 상황 메뉴의 "대표 펫으로"는 기절하지 않은 대표 밖 포켓몬에만 나오고 그 포켓몬을 첫 칸으로 옮긴다(`chooseActive`). 요약의 "대표로"도 같은 규칙이고 요약은 그 포켓몬을 따라간다. "순서 바꾸기"는 고른 칸을 주황(`medicineOrange`, 0.3 채움과 4 pt 테두리, 6 pt 안쪽)으로 표시하고 안내를 "어디로 이동할까요?"로 바꾼다. 다른 칸을 고르면 두 칸을 바꾸고, 같은 칸이나 Esc는 취소한다. 커서는 마지막에 고른 포켓몬을 따라간다. "이름 바꾸기"는 질문 없이 이름 입력 화면을 한 화면(`dualScreen: false`)으로 열고 지금 별명에서 시작한다. 확정하면 카드·요약·저장된 별명이 바뀌고 파티로 돌아온다. 대표가 바뀌면 펫 그림·이름표·트레이 문구도 새 대표로 바뀐다.
  - 규칙: `adventure::swap_party`(배틀 중 거부, 첫 칸이 바뀌면 `save.pet`의 성장 정보와 그 포켓몬의 `growth`를 맞바꾼다), `adventure::rename_offer`. 이름 입력을 취소하면 포획 별명 제안은 같은 포켓몬일 때만 닫는다(macOS `onCancel`과 같다. 전에는 어떤 취소든 제안을 지웠다).
  - 확인: `swapping_with_the_lead_moves_its_growth`, `switch_picks_a_source_then_a_target_and_lead_needs_a_healthy_member`. 주황 표시는 macOS 참조 렌더를 따로 내보내지 않고 VM 스크린샷으로 확인했다(작은 겹침 하나라 대조 테스트는 생략).
  - VM 확인(2026-12-13): `functional-check.ps1` 19단계(세이브에 대표를 복제해 이상해씨로 키운 둘째를 넣음 → 대표 펫으로 → 다시 실행해 펫이 이상해씨인지 → 순서 바꾸기로 되돌림 → 이름 바꾸기 한 화면 → "가"가 "가ㅋ"로 저장) 포함 108 PASS, FAIL 0. 스크린샷 27a–27g.
- 떠올리기 빌드 soak(2026-12-13): 쉬는 중 2,620 KB, CPU 쉬는 중 0.049%·작업 중 0.443%·식힘 0%, 작업 중 private 증가 16 KB, GDI 0. PASS.

### W6 체육관, PC, 라운지, 교환, 통신 배틀

화면 목록(macOS 원본): 배지 케이스·도전 `HGSSGymChallengeView`, 체육관 컷인 `HGSSGymCutIn`, 관장 등장 `HGSSGymLeaderOverlay`, 출전 포켓몬 고르기 `HGSSGymPartyPicker`, 라운지 `HGSSLoungeView`(`HGSSLoungeRenderer`·`HGSSLoungeScene`, 안내·회복·에스코트), 상점 `HGSSShopScreen`, BP 교환, PC `HGSSPCStorageView`, 교환 `TradeCenter`·`HGSSTradeScreen`·`HGSSTradeSequence`, 통신 배틀 `HGSSLinkBattleEntryScreen`·`HGSSLinkBattleScreen`.

- 결정(2026-12-13 사용자): (나) Direct3D 11로 옮긴다(스펙 P8). 같은 날 실제 메시(삼각형 약 2,000개, 256×192 직교)를 잰 뒤 (가) CPU 래스터라이저로 바꿨다: 새 의존성이 없고 Mac에서 참고 이미지와 비교할 수 있으며, VM에는 GPU 가속이 없어 Direct3D도 WARP로 돈다. 아래는 결정 전 기록이다. 라운지는 macOS가 SceneKit(Metal)으로 포켓몬센터 3D 모델을 DS 카메라로 그린다(`HGSSLoungeRenderer`). PC·상점·회복·BP 교환은 라운지 안의 시설로만 열린다. Windows 앱은 GUI 프레임워크와 새 의존성 없이 GDI로 그리므로, 3D를 옮기려면 (가) 소프트웨어 3D 래스터라이저를 직접 짜거나 (나) Direct3D 11을 `windows-sys`로 직접 쓰거나 (다) 3D 대신 시설 목록 화면으로 PC·상점·회복만 여는 방법이 있다. (가)·(나)는 규모가 크고 쉬는 동안의 CPU·메모리 기준에 영향을 주며, (다)는 "macOS와 같은 UI"에서 벗어난다. 결정 전에는 라운지와 그 안의 PC·상점·BP 교환을 옮기지 않는다.
- 결정(2026-12-13 사용자): macOS와 같은 프로토콜로 넣는다(스펙 P8). 아래는 결정 전 기록이다. 교환과 통신 배틀은 macOS `LocalTrade`가 같은 네트워크의 다른 앱과 직접 연결한다. Windows가 macOS와 교환하려면 같은 발견·전송 프로토콜(Bonjour/TCP 형식, 세이브 검증 `PokemonLegality`)을 맞춰야 하고, 방화벽 허용 창이 처음 뜬다. 네트워크·개인정보 경계를 바꾸는 결정이라 사용자 승인 전에는 옮기지 않는다.
- [x] 배지 케이스 `HGSSGymChallengeView`(`ui/badges.rs`): 메인 메뉴 "배지"로 연다. 제목 줄(배지 아이콘·"배지"), "관동 배지"와 막대 8개·"n/8", 남색 배지 상자(4열, 칸마다 그림자 타원·배지·짧은 이름, 고른 칸 금색 테두리), 다음 관장(또는 이긴 관장) 카드(다듬은 관장 그림, "다음 관장/이긴 관장", "웅 · 회색시티", 닫힌 볼과 "포켓몬 n마리", 대표 포켓몬과 레벨, 상금, 걸린 배지를 −14° 돌려 그림, 도전 또는 "승리"), 여덟 개를 모두 모으면 완성 카드, 아래에 "배지를 모아 보세요."와 돌아가기를 그린다. 키는 macOS `handle(_:)`와 같다(←→ 읽는 순서로 잠긴 배지 건너뛰기, ↑↓ 4열 격자 `GameGridNavigation`, ↓·Enter로 도전 또는 돌아가기, Esc 닫기). 대표 포켓몬 레벨이 내 대표보다 높으면 산호색 굵게, 도전할 수 없으면 그 이유(`challengeHint`)를 산호색으로 보인다.
  - 대조(`badge_case_matches_the_macos_render`, 커서가 배지·도전·돌아가기에 있을 때): 허용치 24 밖 64개 이하로 통과. macOS 참조는 `cacheDisplay`로 찍어 `colorMultiply`가 빠지므로, 아직 얻지 못한 배지가 컬러로 나온다. 실제 앱은 0.08 흰색을 곱한 검은 실루엣이고, Windows도 원본 코드대로 실루엣으로 그린다. 그래서 배지 칸은 비교 함수의 큰 차이 기준(170)으로만 본다.
  - 결정(2026-12-13): 선택 칸 테두리의 0.5초 깜박임은 쉬는 동안 타이머 0개 규칙 때문에 켜 둔 채로 그린다(`ponytail:` 표시). 재대결(`GymRematch`, 8개 뒤 요일·시간 일정)과 보스 쪽(그린·레드)은 옮기지 않았다. 체육관 컷인 `HGSSGymCutIn`과 관장 등장 `HGSSGymLeaderOverlay`는 W7 애니메이션으로 옮긴다.
- [x] 체육관 배틀(`battle/gym.rs`, `battle/game.rs`, macOS `GymBadge`·`startGymBattle`): 관장 여덟 명의 파티·상금·기술머신과 다음 배지만 도전할 수 있는 규칙을 옮겼다. 관장은 포켓몬을 차례로 내보내고, 도망은 막히며 볼은 튕겨 나간다. 이기면 배지·날짜·상금·기술머신을 받고 파티를 회복한다. 배지 케이스의 도전은 "{관장}에게 도전할까요?"(도전한다/그만둔다, `HGSSConfirmationPanel`, `ui/confirm.rs`)를 거쳐 시작한다. 배틀 중 도망 자리는 "포기"이고, "관장전을 포기하시겠습니까?" → "포기하면 패배로 처리돼요."와 잃는 돈 → 패배 처리(배지·상금 없음, 회복 없음) 순서로 묻는다.
  - 배포 자산(스펙 P3): `make windows-build`가 `MenuUIIcons/gym-badge-*.png`와 `TrainerSprites/*.png`(32 KB)를 dist에 더 복사한다.
  - 옮기지 않은 것: 상대 AI의 교체 판단, 재대결, 그린·레드, 몇몇 관장 대사.
  - VM 확인(2026-12-13, Windows 11 ARM64): 배지 케이스·도전 확인·두 화면 체육관 배틀·포기 확인·패배 처리가 통과했다(돈 5000→4824, 배지 0, 배틀 없음). 전체 121개 통과.

### W7 애니메이션과 기술 연출

- [x] 기술 타임라인(`LocalMoveTimeline` 일반 연출, `adventure::Motion`, `ui/battle.rs` `Effect`): 기술 페이지마다 공격하는 쪽이 앞으로 나갔다 돌아오고(`sin(p·π)·12`), 타입별 일반 효과(전기·불꽃·물·풀·얼음·에스퍼·날개·충격·회복, macOS `fallbackEffects`)를 24틱 그린 뒤 HP 막대가 18틱 동안 줄어든다. 30 Hz `SetCoalescableTimer`는 움직이는 동안만 켜고, 페이지 시간은 연출 길이에 0.4초를 더한 값(최소 1.2초)이다. 테스트 `a_move_page_scrolls_hp_after_its_effect`.
- [x] 패배 페이드(`HGSSDefeatTimeline`): 장면이 16틱 동안 하얘지고, 이어서 대화창이 16틱 동안 하얘진다. 구조 화면은 8틱 동안 검은색에서 밝아지고, 나갈 때 다시 8틱 동안 어두워진다. 내 포켓몬은 숨기고, 기절한 상대도 숨긴다.
- [x] 야생 조우 전환(`HGSSWildEncounterTransition`, `ui/transition.rs`): 배틀하기를 누르면 대기 필드 위에서 밝기가 두 번 번쩍이고(밤에는 어둡게), 32×32 칸 24쌍이 가운데부터 검게 닫힌다(52프레임, 30 Hz). 끝나면 배틀이 시작되고, 그동안 키와 클릭은 기다린다. 애니메이션 끄기면 바로 시작한다. 테스트 `flashes_then_closes_in_pairs`.
- [x] 체육관 컷인(`HGSSGymCutInTimeline`·`HGSSGymCutInOverlay`, `ui/gym_cut_in.rs`): 체육관 배틀 첫 화면 위에 흰 번쩍임, 지그재그로 열리는 관장 배너와 스크롤, VS 네 개가 2배에서 1배로 줄어드는 장면, 어둡게 미끄러져 들어오는 관장 얼굴, 두 번째 번쩍임과 이름, 흰색 페이드를 113프레임(3.8초) 그린다. 그동안 첫 페이지는 기다리고 키는 받지 않는다. 그림은 `HGSSGymLeaderArtwork`의 배너·VS·얼굴(76 KB)을 dist에 복사한다. 애니메이션 끄기면 마지막 장면을 1초 보인다. 레드의 타일 전환은 레드를 옮기지 않아서 넣지 않았다. 테스트 `the_cut_in_follows_the_hgss_states`.
- [x] 경험치 막대 차오름(`BattleExperienceTimeline`, `LocalBattleExperiencePresentation`): 경험치 페이지에서 막대가 레벨마다 한 구간씩 36~90틱 동안 차오르고, 레벨 경계에서는 꽉 찬 막대를 12틱 보인 뒤 레벨 숫자가 오른다. 벤치에 있던 포켓몬은 문장만 보인다(원작 `Task_GetExp`). 테스트 `the_exp_rail_fills_level_by_level`.
- [x] 관장전 결과(`HGSSGymLeaderOverlay`의 result 단계, `GymLeaderTimeline(result:)`): 관장전이 끝나면 마지막 문장과 함께 관장 그림(`TrainerSprites/<id>.png` 2배, 기준선 236)과 종이 띠의 "{관장}에게 승리!" 또는 "다음 도전을 준비하자."를 보인다. macOS도 vs·소개·볼 던지기 단계는 쓰지 않고 결과 단계만 쓴다. 움직임이 없는 장면이라 타이머를 더 켜지 않는다.
- [x] (아래 "배틀 등장(2번)"에서 옮김) 배틀 등장(`BattleEntranceTimeline`, 347줄, `HGSSPartyGauge` 117줄): 플랫폼과 포켓몬이 미끄러져 들어오고, 관장이 소개 애니메이션과 함께 서고, 파티 게이지 볼이 나오고, 트레이너 뒷모습이 볼을 던져 포켓몬이 나온다(이로치면 원작 기술 재생기로 반짝임). 플랫폼 OBJ·던지기 셀·볼 열림 그림이 따로 있고 단계별 타이밍을 원작과 대조해야 해서 별도 단계로 남겼다. 지금 Windows는 두 포켓몬이 처음부터 서 있다.
- [x] 남은 작은 연출: 교체 커서 맥박(`HGSSBattleSubMenuCursor`, `ui/battle_party.rs`)과 배지 깜박임. 배지 깜박임은 2026-12-14에 `HGSSBadgeAwardScreen`을 `ui/badge_award.rs`로 옮겼다: 관장을 처음 이긴 배틀을 나가면 위 화면에 배지가 커지며 떨어지고(번쩍임·빛줄기·반짝임 시간표 그대로) 아래 화면에 "관장 선택"(빨강)과 "메뉴"(파랑) 버튼을 보인다. 16 ms 타이머는 배지가 움직이는 동안만 켜고, 반짝임 사이에는 다음 반짝임까지 잔다. 애니메이션 끄기면 마지막 모습만 그린다. 테스트 2개(시간표, "웅에게서 그레이배지를 받았다!" 문구). 트레이너 볼 전환(`HGSSTrainerEncounterTransition`)은 게이지 트레이너와 함께 옮겼다(아래 설정 항목).
- [ ] 진화 입자(`HGSSEvolutionArtwork`의 SPL 입자, `HGSSParticleCompositor`): 원작 입자 엔진을 쓰므로 아래 원작 기술 연출 결정과 함께 정한다.
- [ ] 원작 기술 연출(`HGSSOriginalParticleOverlay`와 Particle·`HGSSMove*` 파일, 8,500줄 이상과 그림 7.9 MB): 규모가 커서 일반 연출로 대신했었다. 2026-12-13 사용자 결정으로 원작 엔진을 옮긴다(스펙 P8).
- [x] W7 VM 확인(2026-12-13, Windows 11 ARM64 26300 한국어): `functional-check.ps1` 121개 통과. 배틀하기 0.7초 뒤 조우 전환의 검은 칸(`22n2-battle-transition`), 도전 2.6초 뒤 관장 컷인의 VS·배너·관장 얼굴(`30b2-gym-cut-in`), 그 뒤 체육관 배틀 두 화면을 스크린샷으로 확인했다. soak 통과: 쉬는 동안 사설 메모리 2,632 KB·CPU 0%, 작업 중 CPU 0.497%·사설 메모리 증가 12 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 164→166→166.
- 결정(2026-12-13 사용자 "소리는 아직 안쓸게"): 소리는 넣지 않는다(스펙 P6). 아래는 결정 전 기록이다. P6 소리. 넣을지, 넣으면 어느 API(`PlaySound`·`XAudio2`·WASAPI)를 쓸지 정하지 않아서 소리는 넣지 않았다.

### 2026-12-13 결정 뒤 순서

1. 바탕화면 펫 배치(`DesktopPetLayout`, 미니 펫 포함): 춤 높이·기울기, 조우 느낌표, 기절 표시, 진화 알림, 이로치 미니 아이콘.
2. 배틀 등장(`BattleEntranceTimeline`, `HGSSPartyGauge`).
3. 원작 입자 엔진과 기술 연출, 진화 입자.
4. 라운지(CPU 래스터라이저)와 PC·상점·회복·BP 교환.
5. 교환과 통신 배틀(`LocalTrade` 프로토콜).
- [x] 바탕화면 펫 배치(1번, 미니 펫 포함): `pet_layout.rs`가 `DesktopPetLayout`·`PetSurfaceMetrics`·`PetNameplate` 배치·`HGSSFieldExclamation.origin`·`PetJump`를 옮겼고, `pet_surface.rs`가 macOS 표면(144×156 pt, 미니 84×108 pt)에 스프라이트·이름판·알림 하나를 그린다. 춤은 창을 올리던 방식 대신 0.36초 코사인 바운스와 ±4° 기울기로 스프라이트만 움직이고, 걷기 깡충에는 착지까지 찌그러짐이 붙는다. 기절은 회색 55 %와 기절 판, 진화 대기는 "오잉..?" 말풍선, 야생 대기는 느낌표, 이로치는 `-shiny` 스프라이트와 미니 아이콘을 쓴다. 테스트 7+3개.
  - [x] 2026-12-14 크기 수정: 스프라이트를 원화 1픽셀당 2 pt로 고정해 그려서 80픽셀 리자드가 160 pt가 되어 144 pt 표면 밖으로 꼬리와 발이 잘렸다. macOS `petArtwork`처럼 캔버스 맞춤 × `EvolutionSpriteSizing`(`pet_layout::design`)으로 크기를 정하고, `PetPixelGrid`처럼 1.5픽셀 이상일 때만 정수로 맞춘다(`art_pixels`). 테스트 `the_sprite_fits_its_surface`가 DPI 96~288·배율 0.5~3에서 표면 안에 드는지 본다. VM(1024×768, 100 %)에서 잘림 없이 작아진 것을 화면으로 확인했다. 점검 스크립트 `PetPoint`가 창 가운데(높이 0.6)를 누르거나, 비어 있으면 처음 맞는 가장자리 픽셀을 눌렀는데, 작아진 스프라이트에서는 가운데가 비고 가장자리 픽셀은 다음 프레임·걸음에 투명해져 클릭이 뒤 창으로 지나갔다(Claude Desktop·Codex 앱이 떠 있을 때 기술 떠올리기 2개 실패). 투명 픽셀이 클릭을 넘기는 것은 macOS 펫 창과 같아 앱은 그대로 두고, 스크립트가 펫 픽셀 무게중심에 가까운 몸통 안쪽(±6 px도 펫인 곳)을 누르게 했다. 2026-12-15 VM(두 앱이 떠 있는 바탕화면), HEAD+크기 수정 빌드: 기능 확인 132개 통과. soak 쉼 4096 KB·핸들 222·GDI 10, 작업 중 증가 −8 KB, 식힘 CPU 0%. 쉼 CPU는 0.1~0.2%로 수정 전 빌드(0.05~0.1%)와 같은 범위다: Windows 프로세스 CPU 시간은 15.6 ms 단위라 30초 쉼에서 1~3틱 차이이고, 5초 샘플로 보면 두 빌드 모두 쉼 끝 무렵 1~3틱이다. 기능 확인 직후 한 번 1.033%가 나왔으나 이후 다섯 번은 기준(0.5%) 안이었다.
  - [x] 2026-12-14 실제 AI 도구로 확인(VM): Codex CLI 0.177.4(ARM64, 실제 로그인) 두 번 실행에 경험치와 남은 토큰이 올랐다. Claude Code는 계정 플랜이 없어 VM에서 로그인하지 못해, Mac의 Claude Code 2.1.339가 만든 실제 기록(49줄, 사용량 줄 2개)을 VM에 줄마다 이어 써서 재생했다: 남은 토큰 +1148(호스트에서 같은 기록을 `UsageTracker`로 읽은 값과 같다), 쓰는 동안 춤, 끝나면 멈춤. 실행 전 시각의 줄은 macOS처럼 경험치를 주지 않아(`Activity::started`) 재생은 시각을 쓰는 순간으로 바꿨다. Claude Desktop(MSIX `AnthropicPBC.Claude`)의 Work 기록은 `%LOCALAPPDATA%\Claude-Data\anthropicpbc.claude_fnn82j28hfe8t\local-agent-mode-sessions`에 있어 함께 보게 했다(2026-12-15, 스펙 수용 기준 6).
  - 결정 기록: macOS 말풍선 글꼴(시스템 고정폭 black)은 Windows에 없어 Galmuri9 픽셀로 대신한다. 진화 완료 효과의 SF Symbol "sparkles"는 원본 그림이 없어 그리지 않는다(자산 공백). 빛 원·고리 효과는 입자 엔진 단계(3번)에서 함께 넣는다.
  - 춤 비용: macOS처럼 30 Hz로 다시 그린다(절전·배터리에서 15 Hz). 57543480에서 180 ms로 줄였던 결정과 다르므로 soak 수치를 아래에 적는다.
- [x] 배틀 등장(2번): `ui/entrance.rs`가 `BattleEntranceTimeline`·`HGSSPartyGauge`를 옮겼다. 야생은 발판과 함께 반쯤 어두운 채 미끄러져 들어와 밝아지고, HUD와 "야생 …이/가 나타났다!" 뒤 "가랏!"과 주인공 투척, 볼 궤적·회전·흰색 페이드, 잡은 볼(`captureBall`)의 색 틴트로 커지는 등장과 흰 불꽃이 이어진다. 관장전은 컷인 뒤 관장이 발판과 함께 들어와 원작 NANR 등장 시퀀스를 돌고, 양쪽 파티 게이지가 굴러 들어왔다 나가며, 적 볼이 열린다. 알림 중 Enter는 남은 대기를 한 번 줄인다. 그림은 워커가 읽은 뒤 시계를 시작한다. 테스트 5개.
  - 남은 것: 포켓몬 등장 애니메이션(`HGSSPokemonEntry` 길이를 0으로 둠)과 이로치 반짝임은 원작 입자 엔진(3번)과 함께 넣는다.
- [x] 대기 필드에 대표 포켓몬이 두 마리 보이던 문제(2026-12-13 사용자 보고): 패널이 원작 정면 시트(160×80, 두 프레임)를 통째로 넘겼다. macOS `HGSSBattleSpriteStore`처럼 첫 80×80 프레임만 그린다. 대조 테스트는 미리 자른 그림을 넘겨서 놓쳤으므로, 통짜 시트로 확인하는 `the_meadow_draws_one_pose_of_the_lead`를 더했다.

- [x] 세션 활동·토큰 정책 이식(2026-12-13 사용자 요청 "멀티에이전트로 claude, chatgpt 동작 시 펫이 춤추는 지, 토큰 사용 시 대표 펫 경험치 축적"): 점검 결과 Windows는 기록에 새 줄이 붙기만 하면 춤추고 그 줄의 토큰을 모두 적립했다. 그래서 실행 전 턴의 토큰·도구 결과 줄도 적립했고, 끝난 턴도 60초 춤췄으며, 권한·질문 대기와 11분 도구 대기, 백그라운드 명령을 구분하지 못했다. `activity.rs`가 macOS `AgentActivityReader`·`ServiceCommand`를 옮겼고, 감시 스레드(`app/watch.rs`)가 읽은 줄을 넘겨 춤 여부와 확인된 토큰을 `WM_APP_USAGE`로 보낸다. UI의 60초 대기 타이머는 없앴다. 프로세스 정보는 `app/procs.rs`가 읽는다. `.claude/rules/session-activity.md` 표의 행마다 테스트가 있다(34개, 여러 에이전트 동시 작업 포함).
  - 남은 것과 차이는 스펙 수용 기준 6에 적었다. 아래 항목에서 대부분 옮겼다.
  - VM 점검 스크립트는 실제 형식의 줄(타임스탬프·프롬프트·턴 끝)을 쓰도록 바꿨고, Claude와 Codex 동시 작업, 한쪽 종료 뒤에도 춤 유지, 마지막 턴 종료 즉시 쉼, 권한 대기 쉼과 재개, 백그라운드 명령(세션 프로세스의 자식) 동안 춤과 종료 즉시 쉼을 확인한다.
  - VM 확인(2026-12-13, Windows 11 ARM64): `functional-check.ps1` 127개 통과(새 활동 점검 9개 포함, Claude·Codex 동시 작업 뒤 레벨 5→11). soak 통과: 쉬는 동안 사설 메모리 2,944 KB·CPU 0.05%, 작업 중 CPU 2.244%(30 Hz 춤, 바탕화면 펫 단계와 같은 수준)·사설 메모리 증가 200 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 163→165→165.

- [x] 세션 활동의 남은 차이(2026-12-13 사용자 요청 "아직 다른점 해결과 남은 순서 진행"):
  - 출력 파일 확인: Claude 백그라운드 명령은 출력 파일을 연 프로세스만 인정한다(Restart Manager `RmGetList`, macOS `hasOpenFile`). 목록을 얻지 못하면 시작 시각 일치로 판단한다.
  - 홈 폴더 찾기(`AgentHomes`): 실행 중인 `claude`·`codex`(npm `node` 포함) 프로세스 환경에서 `CLAUDE_CONFIG_DIR`·`CODEX_HOME`만 읽는다. 찾은 경로는 `%APPDATA%\PokeAIlday\agent-homes.json`에 남기고 감시에 더한다. macOS의 3초 주기 대신 앞 창이 바뀔 때와 감시 스레드가 깰 때 찾으며, 3초에 한 번 이하다.
  - Orca·Claude Work: 기본 홈에서는 Orca의 Codex 런타임 홈, Orca 프로필마다의 상태 폴더, Claude Work 세션 폴더도 본다. Windows 경로는 macOS `Application Support`에 대응하는 추정이며 실제 Windows판에서 확인하지 못했다.
  - 데스크톱 앱(`DesktopActivityTracker`): Claude Desktop이 앞에 있고 60초 안에 입력이 있으면 춤춘다. Claude Desktop·ChatGPT·Codex 앱 사용 시간은 만남 게이지를 채운다(300초에 가득, 10초 묶음, 토큰 적립 뒤 2분 멈춤). 앞 창은 `EVENT_SYSTEM_FOREGROUND`로 알고, 2초 표본 타이머는 지원 앱이 앞에 있을 때만 돈다. Computer Use 도우미 신호는 Windows판 구조를 몰라 옮기지 않았다.
  - 실행 전 명령: 실행할 때 살아 있는 Claude 세션, 11분 안에 바뀐 Claude 기록, 24시간 안에 바뀐 Codex 기록은 끝 2 MiB를 한 번 읽어 돌고 있는 명령과 열린 턴을 되살린다(적립 없음). 이에 맞춰 `apps/windows/AGENTS.md`의 시작 규칙을 고쳤다.
  - 테스트: `desktop_seconds_ignore_idle_gaps_switching_and_cli_overlap`(macOS `DesktopActivityTrackerTests` 이식), `five_minutes_of_desktop_use_fill_the_encounter_gauge`.
  - VM 확인(2026-12-13, Windows 11 ARM64): `functional-check.ps1` 129개 통과. 새 점검은 세 가지다. 출력 파일을 쥔 명령은 춤추게 하고, 같은 때 시작했지만 파일을 쥐지 않은 미끼 프로세스는 무시한다. `Claude.exe` 창이 앞에 오면 춤추고, 닫히면 쉰다. 쉬는 동안 CPU는 0.156%였다.
  - soak 통과: 쉬는 동안 사설 메모리 3,056 KB·CPU 0.149%, 작업 중 CPU 2.112%·사설 메모리 증가 −96 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 182→184→184.
- [x] 원작 입자 엔진(3번의 첫 부분): `particle.rs`가 `HGSSParticleSimulation`·`HGSSParticleCamera`·`HGSSParticleProjection`을, `particle/raster.rs`가 `HGSSParticleCompositor`(기준 코어의 다각형 순회, Z 버퍼, RGB6/알파5 혼합)와 `HGSSOriginalTextureCache`(GX 변조·타일·A3I5 알파)를 옮겼다. 새 의존성은 없다.
  - 진화 입자: 진화 장면이 13개 이미터 SPA를 워커에서 한 번 시뮬레이션하고 텍스처를 읽는다. 매 프레임 입자 판을 그린다. 시뮬레이션으로 얻은 소용돌이·마무리 길이(201·72프레임)가 macOS 참조값과 같다. 비용은 시뮬레이션 6 ms이고, 장면이 열려 있는 동안만 표본 약 2만 개(4.5 MB)를 둔다. 한 프레임 그리기는 0.36 ms다(맥 release 빌드).
  - 테스트 8개: 고정소수 정규화·삼각표, 스크립트 프레임과 원래 속도, 폴리곤 ID, 카메라 원점·깊이·직교, 빌보드·방향 빌보드·폴리곤 사각형(솔라빔 행렬 포함), 합성기 깊이·혼합, 진화 길이와 그림.
  - 남은 것:
    - 입자는 포켓몬 그림 위에 겹쳐 그린다. 원작처럼 Pokepic 사각형과 깊이로 겨루지 않는다. 진화 장면의 입자는 두 그림보다 앞에 있어서 차이가 없다.
    - macOS 렌더러와의 프레임 단위 픽셀 대조는 하지 않았다.
    - 기술 연출과 이로치 반짝임, 포켓몬 등장 애니메이션은 기술 스크립트 VM(`HGSSMoveScript`·`HGSSOriginalMovePlayback`·`HGSSMoveTaskVisuals`)이 필요하다. 다음 단계에서 옮긴다.
- [x] 기술 스크립트 VM과 이로치 반짝임(3번의 둘째 부분):
  - `particle/script.rs`가 `HGSSMoveScript`의 흐름 제어와 입자 명령을 옮겼다. 함께 옮긴 것은 다음과 같다.
    - 이미터 생성(46~49)과 슬롯·관리자 순서(51·53), 투영·거울(62·63).
    - 작업 이동 경로(65·66·72)와 작업 길이.
    - 배경 전환 대기(19·20, `HGSSMoveBackgrounds.timing`).
  - `particle/callback.rs`는 콜백 17(`HGSSParticleCallback`)을 옮겼다. `particle.rs`에는 전투 위치 표 `variantPosition`·`initialPlacement`·카메라 선택자를, `particle/moves.rs`에는 `HGSSOriginalMovePlayback`의 입자 부분(관리자별 카메라 기록, 작업 삭제 프레임)을 더했다.
  - 이로치 반짝임: 전투 시작에서 이로치 쪽마다 공통 애니메이션 11을 워커가 첫 그림과 함께 시뮬레이션한다. 상대 반짝임은 등장 뒤에 나와서 등장 문구를 그만큼 늦추고, 내 반짝임은 내보낸 뒤 색이 돌아온 다음에 나온다(`BattleEntranceTimeline`). 길이는 51프레임이다. 효과음이 끝나는 22프레임보다 길어서 macOS와 같다. 모션 줄이기에서는 나오지 않는다.
  - `make windows-build`가 `HGSSMoveEffects`(7.9 MB)를 dist에 복사한다.
  - macOS 참조 테스트 4개가 그대로 통과한다: 기술 53·55의 이미터 순서와 52프레임 간격, 기술 463의 72틱 입자 232개(양쪽), 기술 331의 시드 1 난수 146회와 회전값 33965. 반짝임 그림과 전투 시작 시간표 테스트를 더했다.
  - 남은 것:
    - 소리는 내지 않으므로 효과음 대기(29·66)는 시간을 쓰지 않는다. 효과음이 화면보다 긴 기술은 macOS보다 일찍 끝난다.
    - 2D 스프라이트 작업(78)·복제·그림·배경 그림, 작업 시각 효과(`HGSSMoveTaskVisuals`)는 길이만 따지거나 0으로 둔다. 전투 중 기술 연출 화면은 이것들이 있어야 하므로 아직 옛 일반 효과를 쓴다.
    - 등장 애니메이션(`HGSSPokemonEntry`)은 아직 없다.
    - 이로치 반짝임 화면은 VM에서 확인하지 않았다(이로치 만남을 만들어야 한다).
  - 확인: `make windows-check` 테스트 205개 통과(1개 무시), 두 대상 clippy 통과. VM 기능 점검 129개 통과. soak 통과: 쉬는 동안 사설 메모리 3,084 KB·CPU 0%, 작업 중 CPU 2.53%·사설 메모리 증가 232 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 184→188→183.
- [x] 포켓몬 등장 애니메이션과 전투 중 원작 기술 입자(3번의 셋째 부분):
  - 등장 애니메이션: `entry.rs`가 `HGSSPokemonEntry.json`(151종, 앞·뒤)의 포즈와 아핀 트랙을 읽는다. 전투 시작에서 상대는 도착하면서, 내 포켓몬은 색이 돌아오면서 재생한다(`BattleEntranceTimeline`의 `opponentEntryTick`·`playerEntryTick`). 포즈 시트 칸, 이동, 중심+피벗 기준 시계 방향 회전, 확대·축소, 팔레트 덧칠을 그린다(`Canvas::draw_affine`). 등장 길이만큼 반짝임과 등장 문구가 늦어진다. 가장 긴 등장은 67틱이다.
  - 전투 중 기술 입자: 기술 페이지가 오면 워커가 그 턴의 기술들을 한 번에 시뮬레이션하고 텍스처를 읽는다(파싱 10 ms, 기술 하나 평균 0.6 ms·최대 7.5 ms, release). 도착할 때까지 페이지는 첫 프레임에 머문다. 원작 스크립트가 있는 기술은 `LocalMoveTimeline`처럼 준비 동작 없이 원작 길이만큼 재생한 뒤 HP를 18틱 동안 줄이고, 일반 효과와 돌진은 쓰지 않는다. 스크립트가 없거나 카탈로그를 못 읽으면 예전 일반 효과를 쓴다. 비밀의힘(290)은 바늘팔(302) 스크립트를 쓴다. 모션 줄이기에서는 가운데 프레임을 보여준다.
  - 확인: 불꽃세례·물대포·10만볼트(상대 쪽에서)·화염방사의 판을 그려 방향과 위치를 확인했다. 등장 트랙, 회전 그리기, 등장·반짝임 시간표 테스트를 더했다. 기술 대기 흐름 테스트(`a_move_page_waits_for_its_original_animation_once`)는 Windows 전용 앱 모듈에 있어 Windows 대상 clippy로 컴파일만 확인했다.
  - 검증: `make windows-check` 테스트 208개 통과(2개 무시), 두 대상 clippy 통과. VM 기능 점검은 첫 실행에서 Explorer 재시작 직후 펫 오른쪽 클릭이 두 번 모두 사라져 그 뒤 10개가 실패했고, 다시 실행해 129개 모두 통과했다. soak 통과: 쉬는 동안 사설 메모리 3,120 KB·CPU 0.098%, 작업 중 CPU 2.367%·사설 메모리 증가 220 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 182→184→184.
  - 남은 것: 기술의 작업 시각 효과(포켓몬 흔들림·덧칠·숨기기, 배경 그림, 2D 스프라이트, 복제)는 아직 그리지 않는다(`HGSSMoveTaskVisuals`·`HGSSMoveSpriteTracks`·`HGSSMoveCloneTracks`·배경 약 3천 줄). 입자 판은 포켓몬 그림 위에 겹쳐 그린다. 교체·진화 화면의 등장 애니메이션은 아직 없다.
- [x] 기술의 포켓몬 작업 효과 중 많이 쓰는 것(3번의 넷째 부분):
  - `particle/visuals.rs`가 `HGSSMoveTaskVisuals`·`HGSSMoveAffineTasks`에서 흔들기(36), 팔레트 덧칠(34), 직선 이동(52·57, 마지막에 쓴 작업이 위치를 정함), 위치 초기화(62), 숨기기(40), 늘였다 줄이기(42, 그림자 높이 기준 발 보정)를 옮겼다. 스크립트 VM은 이 작업들의 길이를 기다린다. 전투 그림은 이동·배율·덧칠·불투명도를 등장 변환 위에 더해 그린다. 모션 줄이기에서는 macOS처럼 적용하지 않는다.
  - 확인: macOS 테스트(`nativeShakeInitializesBeforeFirstStepAndSupportsAllBattlerSelector`, `native34FixedRoleStillTintsOtherPictureForASelfTargetingMove`, `taskTransformsAreReversibleAndReducedMotionIsStatic`, `affineUsesSourceFirstUpdateAndPackedDurations`, `affineHonorsPackedHoldAndRepeats`)를 옮겼다. 실제 카탈로그로 몸통박치기가 (28, −16)만큼 돌진하고 상대 쪽에서는 거꾸로 가는 것, 10만볼트가 상대를 흔들며 덧칠하는 것을 테스트한다.
  - 검증: `make windows-check` 테스트 213개 통과(2개 무시), 두 대상 clippy 통과. VM 기능 점검 129개 통과. soak 통과: 쉬는 동안 사설 메모리 3,124 KB·CPU 0.099%, 작업 중 CPU 2.585%·사설 메모리 증가 208 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 182→184→184.
  - 남은 것: 복제와 FAA0 발 거리(지금은 원작 기본값 40)는 아직 없다. 회전·타원·스프라이트 작업의 그림 부분은 아래 "그림 작업"에서, 팔레트 33·74와 배경 흔들기는 그다음 항목에서, 배경 그림은 "기술의 배경 그림"에서 옮겼다.
- [x] 기술의 배경 효과(3번의 다섯째 부분):
  - 배경 팔레트 페이드(33, 109개 기술), 흑백(74), 배경 흔들기(36의 비트 1024, 68)를 옮겼다. 배경은 스크롤만큼 지도에서 감싸며 잘라 그리고(`HGSSNativeBackgroundSampler`), 흑백 다음 페이드를 입힌다. 그림 밖 바탕색도 페이드된 0번 색이다. 스크립트가 33의 길이를 기다리게 되어 10만볼트처럼 배경을 먼저 어둡게 하는 기술은 13프레임 늦게 친다(macOS와 같음).
  - 확인: 대폭발이 배경을 흰색 15/16까지 덮었다가 (±16, ±16)으로 흔드는 것을 실제 카탈로그로 테스트한다.
  - 남은 것: BG2 흔들기(68의 6번째 인자)와 33의 뱅크 8·9(그 층을 그리지 않음), 화면 밝기, 배경 덧칠(9 등), 배경 그림은 아직 없다.
  - 검증: `make windows-check` 테스트 214개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. soak 통과: 쉬는 동안 사설 메모리 3,076 KB·CPU 0.049%, 작업 중 CPU 2.678%·사설 메모리 증가 188 KB·GDI 0, 식은 뒤 CPU 0%, 핸들 182→184→185.
- [x] 라운지(4번)(라운지 설정은 설정 화면 항목에서 옮겼다). 2026-12-14: 대전 창구가 통신 대전 화면을 열고, 화면을 닫으면 교환 창구처럼 문 밖으로 나온다:
  - [x] 렌더러 `lounge/render.rs`: `HGSSLoungeRenderer`·`HGSSLoungeFloorMesh`·`HGSSLoungeCamera`를 CPU 래스터라이저로 옮겼다. 256×192, 타입 4 직교 카메라(1 단위 ≈ 1픽셀), 최근접 텍스처(반복·거울·고정), 정점색 곱, 재질 알파, 앞·뒷면 컬링, 알파 테스트(방 0.004, 카드 0.5), 불투명 다음 반투명을 먼 것부터 그린다. SceneKit처럼 선형 색공간에서 곱하고 섞은 뒤 sRGB로 되돌린다(sRGB로 곱하면 9,483픽셀이 어긋났다). 직원 카드, 플레이어 카드, 그림자(16×1.25, 알파 18/31의 절반, 깊이 쓰기 없음), 통신 카운터의 문, 회복기·PC 화면 그림을 그린다. macOS `theHealMachineScreenBrightensWithTheCharge`가 남긴 `lounge-heal-machine-0.png`와 같은 에셋(다른 작업 트리, 이전 버전)으로 비교하면 49,152픽셀 중 646픽셀(1.3%)만 8 넘게 다르고, 모두 1픽셀 이음매다. 테스트는 그 그림의 여섯 픽셀을 확인한다. release 첫 프레임(텍스처 읽기 포함) 9.5 ms.
  - [x] 걷기 `lounge/field.rs`: `LoungeLayout`·`LoungeSpot`·`LoungeWalker`·`LoungeWanderer`·`LoungeGuide`(대사는 macOS 번역 표를 그대로 쓴다). 16프레임 걸음, 8프레임 달리기, 클릭 경로(BFS, 손님을 돌아감), 매트에서 아래로 나가기, 들어올 때·나갈 때 6단계 밝기, 손님 배회(LCRandom, 범위 1). macOS 테스트 7개(`aStepTakesSixteenFramesAndMovesOneTile`, `wallsDoorsAndTheOutsideStayClosed`, `guidesAreReachableAndBlockTheirOwnTile`, `guidesWanderWithinOneTileOfTheirStartLikeHGSS`, `aWalkStepShowsStandingThenAFootLikeHGSS`의 플레이어 쪽, 매트 나가기·들어오기, 직원 클릭)를 옮겼다.
  - [x] 화면 `lounge/view.rs`, `app/panel.rs`: 메인 메뉴의 라운지(마우스·Enter)로 연다. 방 메시와 그림 90개(2.7 MB)는 작업 스레드가 한 번에 읽고(`WM_APP_PANEL_LOUNGE`), 그리기는 디스크를 읽지 않는다(release 한 프레임 1.9 ms). 걷는 동안·손님이 움직이는 동안·밝기가 바뀌는 동안에만 60 Hz `SetCoalescableTimer`(`TIMER_LOUNGE`)를 켜고, 대화 중이거나 멈추면 끈다. 틱은 시계를 따라 밀린 프레임을 따라잡고(최대 30), 보이는 모습이 바뀐 프레임만 다시 그린다. 방향키로 걷고 Shift·Space를 누르고 있으면 달린다. Enter로 앞의 직원·안내원·PC·TV에게 말을 건다. 클릭은 `tile(at:)`처럼 카드, 가장 앞 바닥 타일, PC·TV·자판기 몸체 순서로 타일을 찾아 그리로 걷는다. 대화는 필드 대화창과 예/아니요 창을 쓰고 문구는 macOS와 같다. Esc로 메뉴에 돌아가고, 매트로 나가면 어두워진 뒤 메뉴로 돌아간다. 매트 앞 출구 화살표(`h_exit`)를 그린다. macOS `aClickMapsToTheTileDrawnUnderIt`와 간호사 클릭 확인을 옮겼고, 대화·틱 테스트를 더했다. `make windows-build`가 `HGSSLoungeArtwork`를 복사한다. 확인(2026-12-13, Windows 11 ARM64 VM): `make windows-check` 225개 통과, 기능 점검 129개 통과, 소크 통과(쉼 사설 3,076 KB·CPU 0.05%, 작업 CPU 2.604%·사설 −104 KB, 핸들 182→184→185, GDI 0). 라운지 화면 자체를 누르고 걷는 GUI 확인은 아직 하지 않았다.
  - [x] 회복 `lounge/healing.rs`, `adventure.rs`(`heal_at_center`), `lounge/view.rs`: 충전 규칙(`TrainerGame+CenterHeal`)은 마지막 회복 뒤 8시간 또는 토큰 150만 개 중 먼저 차는 쪽이고, 첫 회복은 바로 된다. 세이브의 `encounter`에 `last_free_rest_at`·`center_heal_tokens`로 남기며, 새로 확인한 토큰을 경험치·야생 게이지와 같은 자리에서 센다. 회복 기계 화면은 충전이 절반 미만·절반 이상·가득일 때 각각 어두운·중간·가장 밝은 그림이다. 간호사에게 말하면 충전이 찼을 때만 "포켓몬을 쉬게 하겠습니까?"를 묻고, 덜 찼으면 기다리는 이유를 세 쪽으로 말한다. 예를 고르면 `LoungeHealing`을 원작 프레임대로 재생한다(맡기기 21, 공 하나에 14, 기계 73, 받기 21, 인사 8+4프레임, 30 Hz). 공이 쟁반에 하나씩 놓이고, 공·모니터 무늬가 깜박이며, 간호사가 돌아섰다가 인사한다. 재생 중에는 Esc를 포함해 모든 키와 클릭을 받지 않는다. 기계가 멈추면 세이브가 파티의 HP·PP·상태를 되돌리고, 결과 문구를 읽는 동안 타이머는 꺼진다. 파티·요약 화면도 회복된 값을 보인다. macOS 테스트(`CenterHealTests` 4개 묶음, `theHealMachineScreenBrightensWithTheCharge`, `theNurseHealsAfterHerAnimation`의 흐름)를 옮겼다. Windows 세이브는 작업 스레드가 나중에 쓰고 실패하면 다시 쓰므로 `notSaved` 문구는 없다. 확인(2026-12-13, Windows 11 ARM64 VM): `make windows-check` 234개 통과, 기능 점검 129개 통과, 소크 통과(쉼 사설 3,096 KB·CPU 0.05%, 작업 CPU 2.443%·사설 +216 KB, 핸들 182→186→182, GDI 0). VM에서 간호사에게 직접 말을 걸어 보는 GUI 확인은 아직 하지 않았다.
  - [x] 자판기 `adventure.rs`(`vend`), `lounge/view.rs`: HGSS scr_seq_0794_T07R0106 script 3처럼 돈, 가방 자리 순서로 확인한 뒤 값을 내고 하나를 떨어뜨린다. 1/64 확률로 덤 하나가 나오는데, 덤도 가방 자리를 따로 확인한다. 맛있는물 200, 미네랄사이다 300, 후르츠밀크 350이다. 메뉴는 화면 왼쪽 위 창(폭 240 pt, 행 32 pt, ▶ 커서, 값은 오른쪽 맞춤)이고, 소지금 창은 (288, 0) 192×96이다. ↑↓는 끝에서 돌고, Esc는 "그만둔다"와 같으며, 행을 누르면 그 음료를 산다. 산 뒤에는 "덜컹!"과 결과 문구를 보이고 메뉴로 돌아간다. 가방·트레이너 카드의 돈도 함께 바뀐다. `VendingMachineTests` 3개 묶음을 옮겼다. 검사: `make windows-check` 237개, VM 기능 점검 129개 PASS, 소크 PASS(쉼 3,116 KB·CPU 0.147%, 작업 CPU 2.307%·사설 메모리 +204 KB, 핸들 184→186→187, GDI 0).
  - [x] 상점 `shop.rs`, `ui/shop.rs`: `StoreCatalog.offers` 23개(돌 5개는 배지 4개·보유 Lv.25가 되기 전까지 숨김), 해금 조건(배지와 대표 포켓몬 레벨, 돌은 파티·박스 최고 레벨), `purchasableQuantity`, 전부 아니면 없음인 `purchase`, 진화의 돌 첫 해금 안내(한 번, 세이브에 남김)를 옮겼다. 화면은 `HGSSShopScreen` 원작 그림(`HGSSShopArtwork`)이다. 목록은 한 쪽에 6칸이고, ←→로 열 끝에서 쪽을 넘기며, 마지막 행에서 ↓하면 돌아가기로 간다. 수량 상자는 ↑↓ ±1(끝에서 돈다), ←→ ±10(끝에서 멈춘다), 터치 화살표는 끝에서 돈다. 예/아니요, 결과 문구, 잠긴 상품의 이유와 구입 조건도 있다. 상점 그림과 상품 아이콘은 라운지를 열 때 작업 스레드가 함께 읽는다. 클릭은 칸·쪽 화살표·돌아가기·수량 화살표·산다·예/아니요에 맞는다. `ShopKeyboardTests` 4개(커서·쪽·돌아가기, 수량 단계, 터치 화살표, 수량→확인→구입)를 옮겼고, `SHOP_PNG`로 네 화면을 그려 확인했다. 검사(상점과 BP 교환을 함께): `make windows-check` 246개, VM 기능 점검 129개 PASS, 소크 PASS(쉼 3,168 KB·CPU 0.049%, 작업 CPU 2.563%·사설 메모리 +232 KB, 핸들 184→186→186, GDI 0). BP 교환은 같은 화면을 BP로 쓴다(`Currency::BattlePoints`, 다음 항목).
  - [x] BP 교환 `shop.rs`(`bp_offers`, `exchangeable`, `exchange`, `exchange_entries`), `save.rs`(`battle_points`, 0이면 저장하지 않음): `BattlePointCounter`의 두 카운터를 옮겼다. 왼쪽은 돌·영양제·지닌 도구·나무열매 39개, 오른쪽은 기술머신 38개이며 값은 macOS와 같다. 화면은 상점 화면을 BP로 쓴다(`Currency::BattlePoints`, "교환", "{item}을 몇 개 교환할까요?"). 기술머신 칸은 `itemName`(기술머신02)으로 이름을 보이고, 아이콘은 가방과 같은 `HGSSBagArtwork` 디스크 그림을 쓰며, 설명은 "기술 이름: 기술 설명"이다. BP가 모자라거나 가방이 가득 찼거나 배틀 중이면 macOS 문구로 거절한다. 상점에서도 돈이 모자란 상품을 고르면 "잔액이 부족합니다. 필요한 금액: ¥{price}"를 보인다(`HGSSItemBrowser.action`). 수량 창의 설명은 `hgssFit(lines: 2, minimumScale: tight)`처럼 두 줄 안에 들도록 줄인다. `BattlePointsTests`의 상품 구성·교환·거절 묶음을 옮겼다. 링크 배틀 승리 BP(`linkBattlePoints`)는 링크 배틀 항목에서 옮긴다.
  - [x] 첫 방문 안내 `lounge/view.rs`(`show_intro_if_due`): `LoungeIntro.pages` 다섯 쪽을 입장 페이드가 끝난 뒤 한 번만 보인다. 본 기록은 macOS의 `lounge-intro-seen-v3`처럼 이 PC의 표시 설정(`Display.lounge_intro_seen`)에 남긴다. 마지막 쪽의 "설정에서 끌 수 있어요"는 라운지 설정(`LoungeSetting`)을 옮겨야 맞는 말이 된다(남은 것). TV는 macOS 버전 뉴스 대신 원작 대사 "TV가 있다…"를 쓴다. 검사: `make windows-check` 247개, VM 기능 점검 129개 PASS, 소크 PASS(쉼 3,160 KB·CPU 0.049%, 작업 CPU 2.617%·사설 메모리 +384 KB, 핸들 182→186→182, GDI 0).
  - [x] PC 보관함 `storage.rs`, `ui/pc.rs`, `adventure.rs`(`pc_snapshot`, `pc_apply`): `PokemonStorage`를 옮겼다(박스 18개×30칸, 이름 8자, 벽지 16종, 맡긴 포켓몬은 24시간 쉬면 회복). 예전 세이브의 `boxed`는 첫 박스부터 채워 옮기고, 파티가 가득 찬 채 잡으면 박스로 보내고 안내한다. 화면은 `HGSSPCStorageView`를 원작 그림(`HGSSBoxArtwork`)으로 두 화면에 그린다: 위는 정보 패널(번호·이름·성별·타입·레벨·성격·특성·지닌 물건·기술 넷, 기절이면 회색), 아래는 벽지 박스·트레이·손 커서·메시지 창·오른쪽 메뉴다. 메뉴는 이동·데려가기/맡기기·이름 바꾸기·놓아주기·그만두기이고, 박스 이름 칸에서는 점프·벽지(4×4)·이름(한글 두벌식 조합)을 고른다. 박스의 포켓몬을 이동하면 트레이가 열린다. 놓아주기는 마지막 건강한 포켓몬과 학습장치를 지닌 포켓몬을 묻기 전에 거절하고, 아이콘이 1/16씩 줄어든 뒤(그동안만 60 Hz 타이머) 두 문구를 보인다. 그림 68장과 아이콘·앞모습은 작업 스레드가 읽고, 파티가 바뀐 채 닫으면 파티 화면 데이터를 작업 스레드에서 다시 읽는다. `PokemonStorageTests` 12개와 `PCStoragePresentationTests`(그리드 이동, 클릭 위치, 벽지 순환, 메뉴)를 포함해 화면 테스트 11개를 옮겼고, `PC_PNG`로 여섯 화면을 그려 확인했다. 검사: `make windows-check` 269개, VM 기능 점검 129개 PASS, 소크 PASS(쉼 3,444 KB·CPU 0.049%, 작업 CPU 2.288%·사설 메모리 +280 KB, 핸들 182→185, GDI 0). 끌어서 옮기기는 아직 없고(키보드와 클릭만), PC 화면을 VM에서 직접 누르는 GUI 확인은 하지 않았다.
  - [x] 에스코트 `lounge/field/escort.rs`, `lounge/render.rs`, `lounge/view.rs`: `LoungeEscort`를 옮겼다. 교환·대전 카운터에서 "이쪽으로 들어오세요." 뒤 옆걸음, 제자리 돌기, 게이트 열림(한 프레임에 10°), 두 걸음, 게이트 닫힘, 한 걸음, 뒷문 열림(동쪽으로 밀리며 좁아짐), 들어가기, 숨기, 문 닫힘, 페이드아웃 순서로 걷고, 끝나면 화면을 한 번 연다. 나올 때는 반대 순서다. 에스코트 중에는 키와 클릭(Esc 포함)을 받지 않는다. 렌더러는 소품마다 x 확대·y 회전·이동(SceneKit 순서)을 적용해 게이트와 문을 움직이고, 숨은 플레이어는 카드와 그림자를 그리지 않는다. 링크 화면(교환·대전)은 아직 없어서, 들어간 뒤 곧바로 다시 걸어 나온다(`come_out`). `LoungeEscortTests`의 걸음 수·열 위치·게이트 각도·문 프레임·입력 무시·나오기·들어가다 나오기·입장 상태와 "아니요" 응답을 옮겼고, 문이 열린 방이 그림에서 달라지는지 확인한다(`ESCORT_PNG`로 닫힘·게이트 열림·문 열림을 그려 봤다). 검사: `make windows-check` 281개, VM 기능 점검 129개 PASS, 소크 PASS(쉼 3,460 KB·CPU 0.098%, 작업 CPU 2.605%·사설 메모리 +212 KB, 핸들 182→186→182, GDI 0).
  - [x] TV 뉴스(2026-12-14 사용자 결정 "Windows 뉴스 체계 지금 만들기"): macOS `AppVersionNotice.newsByVersion`처럼 Windows 버전마다 뉴스 네 쪽을 `update.rs` `NEWS_BY_VERSION`에 두고, TV는 지금 버전 이하의 가장 새 뉴스를 읽는다. 첫 뉴스(0.1.0)는 라디오 쇼 말투로 "창문 너머에도 포켓몬이 찾아왔다"를 전한다(영어는 `l10n.rs`). 버전을 올리면 그 버전의 뉴스를 더해야 테스트(`the_tv_shows_this_version_s_news`)가 통과한다. 뉴스가 없는 버전 이전에는 원작 대사 "TV가 있다…"를 쓴다.
- [x] 설정 다섯 행과 그 뒤 결정([설정 스펙](../specs/2026-12-13-windows-settings.md)):
  - 설정 화면(`ui/settings.rs`): 알림(트레이 풍선), 언어(시스템·한국어·English), 대기 화면 테마(들판·기존), 라운지 켜기·끄기, 업데이트 확인(`update.rs`·`app/net.rs`, `latest.json`의 `windows` 항목을 읽고 릴리스 페이지를 연다)을 옮겼다. 라운지를 끄면 메인 메뉴가 아홉 칸(상점·보관함·교환 포함)이 된다.
  - 알림(`notices.rs`): 토큰 레벨업, 야생·트레이너 조우, 진화, 기술 배우기, 관장 재대결을 한 번씩 보낸다.
  - 기존 테마 대기 화면(`ui/classic_wait.rs`): 데스크톱 펫 그림과 진화 계열 크기, 조우 제안의 "!"는 macOS `panelOrigin`처럼 몸통 윤곽에 맞춘다(테스트 `the_alert_sits_over_the_upper_right_of_the_body`).
  - 관장 재대결(`battle/gym.rs` `rematch`): 일정·파티·상금만 받는 승리·져도 돈을 잃지 않음과 배지 카드의 재대결 버튼·일정을 옮겼다. 위 "재대결은 옮기지 않았다"를 대신한다. `GymRematchTests` 4개를 옮겼다.
  - 게이지 트레이너(`battle/trainers.rs`): 직업 14종, 야생 세 번 뒤 네 번째 조우, 파티 생성, 도망 불가·볼 튕김·경험치 1.25배·상금 2배·패배 대사, 질문·등장 문구와 직업별 앞모습, 낮·밤 트레이너 전환(`ui/transition.rs` `trainer`)을 옮겼다. `LocalTrainerBattleTests` 8개를 옮겼다. `make windows-build`가 트레이너 그림을 복사한다.
  - 기능 점검 스크립트: 춤 검사 동안 펫을 토스트 영역 밖으로 옮겼다가 끌기 검사 전에 되돌리고, Explorer 재시작 뒤 클릭을 가로채는 SearchHost를 닫는다.
  - 검사: `make windows-check` 315개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과(끌기 검사 전 위치 복원을 더한 재실행). soak 통과(쉼 사설 3,528 KB·CPU 0.049%, 작업 CPU 2.571%·사설 메모리 +144 KB, 식은 뒤 CPU 0%, 핸들 184→183→182, GDI 0).
  - 재대결 알림을 macOS처럼 예약 토스트로 바꿨다(`app/toast.rs`, [설정 스펙](../specs/2026-12-13-windows-settings.md)). VM 기능 점검 23단계가 예약 32개, 첫 시각, 배지를 잃으면 지워지는 것을 확인한다. 2026-12-14 VM(Windows 11 ARM64): 기능 점검 132개 통과, soak 통과(쉼 3892 KB·핸들 211·GDI 16·CPU 0.049%, 작업 4212 KB(작업 중 -132 KB)·CPU 2.625%, 식힘 핸들 206·CPU 0%). 핸들이 이전(187)보다 많은 것은 combase·WinRT를 불러온 몫이고, 작업 중에 늘지 않는다.
  - 2026-12-14: 메뉴 아래 줄과 배지(`MainMenuAttention`, `ui/main_menu.rs` `attention`)를 옮겼다. 배틀·포켓몬 칸에 금색 캡슐을 그리고, 아래 줄은 기다리는 일(조우·트레이너·기술 배우기)을 말한다. 테스트 `the_menu_line_says_what_is_waiting`.
  - 남은 것(당시): 메뉴 아래 줄(`MainMenuAttention`)은 Windows에 아직 없다. 트레이너 배틀과 재대결은 VM에서 직접 눌러 보지 않았다.
- [x] 관장·트레이너전의 상대 이름: `combat.rs` `attack`이 macOS처럼 `can_escape`(`battle.gym == nil`)를 받아 상대 포켓몬을 "상대 ○○"로 부르고, 도망 기술인 순간이동은 "그러나 실패했다!"가 된다(이전에는 관장·트레이너전에서도 순간이동으로 도망쳤다). 상대 기술 예측 시뮬레이션은 macOS 기본값처럼 `true`를 쓴다. 회색시티 관장 패배 테스트가 "야생" 없음과 "상대 " 문구를 확인한다(고치기 전 코드에서 실패함).
- [x] 파티 상태 표시와 트레이너 카드 배지(남아 있던 `ponytail:` 두 곳):
  - 파티 카드(`HGSSPartyGrid`): 기절했거나 상태 이상인 포켓몬은 레벨 대신 `HGSSStatusBadge`(48×20, (10, 66))를 보인다. 대기 화면의 판 그리기(`field_wait::status_badge`)를 같이 쓴다. 테스트 `a_statused_member_shows_its_plate_instead_of_the_level`.
  - 트레이너 카드 배지 케이스(`HGSSTrainerCardScreen.badgeSlot`): 받은 배지를 관장 칸의 오른쪽 아래에 48×48로 그린다. 배지는 순서대로만 받으므로 앞에서부터 배지 수만큼 그린다. 테스트 `the_badge_case_shows_the_earned_badges_in_their_cells`.
  - 검사: `make windows-check` 318개 통과, 두 대상 clippy 통과.
- [x] 기술의 배경 그림(3번의 여섯째 부분, `particle/backgrounds.rs`):
  - `HGSSMoveBackgrounds`·`HGSSBackgroundPaletteCycles`·`HGSSMoveBackgroundCompositor`와 `HGSSMoveScreenTracks`의 배경 부분(팔레트 전환 1, 알파 전환 0, 86의 속도)을 옮겼다. 원작 스크립트에서 배경 그림을 쓰는 기술은 55개다(사이코키네시스·고속이동·파괴광선 등). 스크립트 VM이 16·17·18·21·86(34는 16으로)을 변수와 함께 기록하고, 기다림(19·20) 시간도 같은 함수로 잰다.
  - 그리기: 기술 페이지가 오면 워커가 그 턴의 배경 그림과 팔레트 순환 색인 그림만 읽는다. 원작 프레임마다 UI 스레드가 256×192를 합성해 배틀 배경 자리에 그린다(검게 바뀌었다가 새 그림으로 바뀌는 팔레트 전환, BG3 스크롤, 팔레트 순환, 좌우 반전, 알파 합성). 흔들기(68)는 스크롤이 쓰는 축에는 더하지 않는다. 뱅크 0의 팔레트 페이드와 흑백은 배틀 배경에만 입힌다.
  - 옮기지 않은 것: 래스터 띠(플래그 32, 쓰는 기술 없음), 태스크 76의 래스터 왜곡, 뱅크 9 페이드, 스프라이트 시스템 로드(56) 직전 스크롤 반복.
  - 확인: macOS `HGSSMoveScreenTracksTests`(팔레트 전환·86), `HGSSMoveBackgroundMotionTests`(층·알파·스크롤), `HGSSBackgroundPaletteCyclesTests`(시계, 사이코키네시스의 역순, 멈춘 팔레트), `HGSSMoveBackgroundsTests`(카탈로그 50개, 그림 3장씩)를 옮겼다. `MOVE_BG_PNG`로 사이코키네시스·고속이동·파괴광선의 배경을 그려 봤다. `make windows-build`가 `HGSSBattleBackgrounds`(1.9 MB)를 복사한다.
  - 검사: `make windows-check` 326개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. 소크는 아래 알림 아이콘 빌드와 함께 쟀다.
- [x] 그림 작업(3번의 일곱째 부분, `particle/visuals.rs`):
  - `HGSSMoveTaskVisuals`에서 바깥 모듈 없이 그릴 수 있는 그림 작업을 옮겼다. 회전(4 쪼기, 9, 25 애교부리기, 27 바둥바둥), 원·타원 이동(8, 10 지옥의바퀴, 30, 60), 흔들기(11, 18, 24 지진의 배경·그림 흔들기와 배경 덧칠, 28 매그니튜드), 확대·찌그러짐(13 성장, 14, 43 속이다), 순간이동(15), 덧칠(16 플래시), 숨기기(23), 깜박임(50), 이동(29, 51), 돌진(47·48, `HGSSMoveLungeTracks`)이다. `HGSSMoveAffineTasks`의 튀어오르기(19)·뽐내기(31)·비축하기(53)·괴력(5)·벌크업(6)과 스프라이트 작업의 그림 부분(3, 5, 6, 7, 9)도 옮겼다.
  - 그리기: 작업의 회전과 회전 중심(점)을 `Picture`에 더해, 등장 회전 위에 더해 그린다(`originalRotation`, `originalRotationAnchor`).
  - 확인: macOS `HGSSMoveSpriteTracksTests`의 그림 부분(쪼기, 지옥의바퀴·지진, 깜박임·이동, 비축하기, 애교부리기·바둥바둥, 순간이동), `HGSSMoveAffineTasksTests`(튀어오르기), `HGSSMoveLungeTracksTests`를 옮겼다(테스트 11개).
  - 검사: `make windows-check` 338개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. 소크 통과: 쉼 3,652 KB·CPU 0%, 작업 CPU 2.274%·+148 KB, 식힘 0%, 핸들 187→188→187, GDI 16 고정.
  - 남은 것: 매그니튜드(28)는 위력을 받지 않아 가장 약한 흔들기로 그린다. 61(울부짖기 퇴장)·77(바톤터치)·12·37·67·79·71처럼 그림 중심이나 바깥 모듈이 필요한 작업, 스프라이트 작업의 8(꿰뚫어보기)·11(화면 밝기)·12·13, 고스트·복제·2D 스프라이트는 아직 없다. 대부분은 아래 "물기둥·고스트·화면 밝기"와 "그림 복사·자르기·래스터"에서 옮겼다.
- [x] 2D 스프라이트(3번의 여덟째 부분, `particle/sprites.rs`):
  - `HGSSMoveSpriteEffects`(NARC 22~25 카탈로그, 리소스 28개)와 `HGSSMoveSpriteTracks`의 작업 1~26(25종)을 옮겼다. 스크립트 VM이 78을 리소스·매니저와 함께 기록하고, 카탈로그의 NANR 길이로 작업 길이를 정해 기다리며, 80이 같은 매니저의 스프라이트를 멈춘다.
  - 그리기: 기술 페이지가 오면 워커가 그 턴 스프라이트 작업의 셀 그림만 읽는다. 전투 화면은 그림 뒤 스프라이트를 배경 다음에, 나머지를 입자 판 다음에 그린다. OBJ는 회전 중심 기준 배율·회전과 BLDALPHA(EVA·EVB) 섞기로 그린다(`Canvas::draw_object`). 셀 덧칠(23 뿌리박기)도 입힌다. `make windows-build`가 `HGSSMoveSprites`(624 KB)를 복사한다.
  - 확인: macOS `HGSSMoveSpriteTracksTests`의 스프라이트 쪽(발톱 넷, 고드름침, 화남 표시, 하드플랜트, 삼키기, 바톤터치, 도우미, 뿌리박기, 조수, 조이기·뼈다귀부메랑·꿰뚫어보기·트집, 검은눈빛·트릭·염동력)을 옮겼다. 실제 카탈로그로 조이기·뼈다귀부메랑·뽐내기·하드플랜트를 그려 봤다(`MOVE_SPRITE_PNG`).
  - 검사: `make windows-check` 352개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과(첫 실행은 오른쪽 클릭 연쇄 실패 10개, 재실행 통과). 소크 통과: 쉼 3,632 KB·CPU 0.05%, 작업 CPU 2.879%·+84 KB, 식힘 0%, 핸들 187→188→187, GDI 16 고정.
  - 남은 것: 79의 관리 스프라이트(원작 작업 49, 파도타기의 물기둥), 이중 크기 아핀 OBJ(검은눈빛 얼굴 등), OBJ 모자이크·창 마스크, 화면 밝기는 아직 없다. 대부분은 아래 "물기둥·고스트·화면 밝기"와 "그림 복사·자르기·래스터"에서 옮겼다.
- [x] 스프라이트 기준점과 그림 복제(3번의 아홉째 부분, `particle/clones.rs`):
  - 스프라이트 작업 5·6·7·10·12·15·17·24는 macOS `spritePoints`처럼 그림 기준점(`picturePoint`, y 오프셋 반영)을, 23은 그 x와 고정 y를 쓴다.
  - `HGSSMoveCloneTracks`의 핵심을 옮겼다: 스크립트 VM이 56~61·81~83과 복제 관련 원작 작업을 기록하고, 복제 생성(선택자 0~7의 싱글 대체 포함)·따라가기·멈춤·삭제·81/82 보이기, 작업 75(틱·BG/그리기 우선순위), 38(EVA·EVB 보간), 11(사이코키네시스 늘이기), 36의 512 비트(묶음 흔들기, 겹치면 두 자세 모두 그림), 7·22 제거를 따른다. 그리는 작업(`isDrawn`)이 도는 동안만 그리고, BG 우선순위가 1보다 크면 그림 뒤에, 아니면 입자 판 다음에 그린다.
  - 확인: macOS `HGSSMoveCloneTracksTests`의 38·따라가기·81/82·75·선택자·흔들기·그리기 조건 사례를 옮겼다. 실제 스크립트로 사이코키네시스(93)의 늘어난 반투명 복제와 브레이브버드(413)의 섞기 값을 확인했다.
  - 검사: `make windows-check` 361개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. 소크 통과: 쉼 3,624 KB·CPU 0%, 작업 CPU 2.571%·+140 KB, 식힘 0%, 핸들 187→188→187, GDI 16 고정.
  - 남은 것: 복제는 만든 순간의 그림 대신 그쪽의 현재 그림을 쓴다(변신).
- [x] 복제 작업 나머지(3번의 열째 부분, `particle/clone_tasks.rs`):
  - `HGSSMoveManagedTasks`(8 전광석화 잔상, 17 나이트헤드, 23, 26, 35 확대, 63 팔레트), `HGSSMoveDestinyBondTracks`(32 길동무), `HGSSMoveTailGlowTracks`(59 꼬리반짝임, 톤 196), `HGSSMoveRolePlayTracks`(70 역할), `HGSSMoveMimicTracks`(58 흉내내기), `HGSSMoveDarkVoidTracks`(75 다크홀 하위 유형, 캡처 시드), `HGSSMoveSuperpowerTracks`(56), `HGSSMoveHyperVoiceTracks`(55)의 복제 쪽을 옮겼다. 이 작업들의 길이를 스크립트가 기다린다.
  - 그림 쪽: 하이퍼보이스는 154틱까지 그림을 숨기고, 꼬리반짝임은 그림을 한 프레임 늦게 민다.
  - 복제의 팔레트 톤·덧칠을 그린다. OBJ 창 복제(55·56의 0번, 80~83의 1번)는 그리지 않는다.
  - 확인: macOS `HGSSMoveCloneTracksTests`의 길동무·꼬리반짝임·OBJ 창·역할·다크홀 사례와 `HGSSMoveManagedTasksTests`·`DestinyBond`·`Mimic`·`TailGlow`·`DarkVoid` 트랙 테스트를 옮겼다.
  - 검사: `make windows-check` 376개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. 소크 통과: 쉼 3,656 KB·CPU 0.049%, 작업 CPU 2.5%·+148 KB, 식힘 0%, 핸들 189→188→187, GDI 16 고정.
  - 남은 것: 아래 "OBJ 창·모자이크"에서 이어졌다.
- [x] OBJ 창·모자이크(3번의 열한째 부분):
  - 69 모자이크(`HGSSMoveMosaicTracks`): 켜진 복제가 MOSAIC 레지스터를 함께 쓰고, 화면에 맞춘 DS 블록이 첫 텍셀을 복사한다(`Canvas::draw_masked_object`). 올라가는 작업의 정리 프레임은 복제를 숨긴다.
  - 다크홀 WIN0: 가라앉는 복제는 창(아래쪽 띠 또는 오른쪽 아래 상자) 안에서 보이지 않는다.
  - OBJ 창 배경(`HGSSBattleScene.nativeBG2Layer`): 창 복제의 모양 안에 하이퍼보이스는 줄마다 일렁이는 전장 배경을, 괴력(56)은 첫 프레임에 전장 배경을, 80~83은 `HGSSNativeWindowArtwork` 그림을 스크롤과 EVA·EVB로 채운다. 창 안에서 BG3는 보이지 않고, 80~83은 그림과 입자도 창 밖으로 뺀다. 워커가 필요한 그룹 그림만 읽고, `make windows-build`가 폴더(112 KB)를 복사한다.
  - 확인: macOS `HGSSMoveMosaicTracksTests`와 `mosaicRegisterIsSharedByEveryPreviouslyEnabledCopy`를 옮겼다. 다크홀 창 사각형, 모자이크 블록·창 가림 그리기, 실제 스크립트의 하이퍼보이스(293) 래스터와 106의 창 그림을 확인했다.
  - 검사: `make windows-check` 380개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. 소크 통과: 쉼 3,656 KB·CPU 0.1%, 작업 CPU 2.49%·+140 KB, 식힘 0%, 핸들 189→188→187, GDI 16 고정.
  - 남은 것: 모자이크의 프레임 간 래치·체력 상자 열, 내려가는 모자이크의 28번 줄 찢김, BG2 스크롤(`bg2Offset`)과 창 그림의 팔레트 8 페이드, 괴력 창 안 OBJ 가림은 아직 없다. 변신은 Windows에 모습 바꾸기 자체가 없어 복제도 현재 그림을 쓴다.
- [x] 물기둥·고스트·화면 밝기(3번의 열두째 부분):
  - 명령 79와 원작 작업 49(`HGSSMoveAssetNativeTasks`): 파도타기의 물기둥 슬롯이 두 번의 12단계 아핀과 EVA·EVB 페이드로 솟았다가 사라진다. 플레이어 쪽은 그림 뒤에 그린다.
  - 작업 7·22(`HGSSMoveGhostTracks`): 그림자분신의 네 복사본(톤 196·128, 빠른 쌍과 느린 쌍)과 작아지기의 세 복사본을 원작 발 보정과 함께 복제 앞 순서로 그린다. 22는 그동안 본 그림을 숨긴다.
  - 화면 밝기: 명령 85(`HGSSMoveScreenTracks.brightness85`)는 BG2·BG3·OBJ·백드롭을, 스프라이트 작업 11은 BG0·BG2·BG3를 흰색으로 밝힌다. 줄임 모드에서는 끈다.
  - 확인: macOS `HGSSMoveAssetNativeTasksTests`, `HGSSMoveGhostTracksTests`, `HGSSMoveScreenTracksTests`의 밝기 테스트를 옮겼다. 실제 스크립트로 파도타기(57) 물기둥, 그림자분신(104)·작아지기(107) 복사본, 231의 밝기를 확인했다.
  - 검사: `make windows-check` 388개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과. 소크 통과: 쉼 3,664 KB·CPU 0.099%, 작업 CPU 2.35%·+144 KB, 식힘 0%, 핸들 187→188→187, GDI 16 고정.
  - 남은 것: 물기둥 세 OBJ의 타일별 샘플링(지금은 셀 하나로 그린다), 224의 팔레트 전환과 겹친 밝기 한 단계 지연은 없다.
- [x] 그림 복사·자르기·래스터(3번의 열셋째 부분):
  - 그림 트랙(`HGSSMovePictureTracks`): 명령 31·32·61·68·69를 읽어 BG2 복사본과 그 위치 프레임을 따른다.
  - BG2 복사본: 신통력(37)은 세 단계로 줄을 휘고 그동안 대상을 숨긴다. 원한(20)은 복사본을 절반 어둡게 하고 줄을 흔들며 그림 위에 섞는다. 악몽(79)은 넓어지는 WIN0 안에만 복사본을 보이고 대상 그림을 두 줄 띠로 자른다. 녹기(12)는 줄마다 원작 소스 오프셋으로 녹았다가 돌아온다.
  - 자르기: 구멍파기(67)가 그림을 발 선 아래로 가라앉히거나 끌어올리고, 자른 동안 그림자를 숨긴다.
  - 61(울부짖기·날려버리기 퇴장)과 71(가로채기의 세 번 가로지르기), 77(바톤터치)을 옮겼다. 77은 기술 스크립트에 없고 교체 연출에서 쓴다.
  - 래스터 76(`HGSSMoveRasterTracks`): BG3의 160줄을 사인으로 흔든다. 기술 배경과 기본 배경 모두에 적용한다.
  - 확인: macOS `HGSSMovePictureTracksTests`, `HGSSMoveCropTracksTests`, `HGSSMoveNightmareTracksTests`, `HGSSMoveExtrasensoryTracksTests`, `HGSSMoveSpiteTracksTests`, `HGSSMoveAcidArmorTracksTests`, `HGSSMoveBatonPassTracksTests`, `HGSSMoveSnatchTracksTests`, `HGSSMoveRasterTracksTests`를 옮겼다. 실제 스크립트로 326·180·166·151의 복사본, 91·166의 자르기, 46·289의 미끄러짐을 확인했다.
  - 검사: `make windows-check` 397개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과(첫 실행은 알려진 우클릭 연쇄 실패 10개, 다시 돌려 통과). 소크 통과(교체 화면 움직임 포함): 쉼 3,640 KB·CPU 0.098%, 작업 CPU 2.759%·+176 KB, 식힘 0%, 핸들 187→188→187, GDI 16 고정.
  - 남은 것: 스크립트 길이를 정할 때 구멍파기는 발 거리를 몰라 22로 둔다. 가로채기의 깊이 순서와 반대로 돌아선 그림, 변신의 그림 바꾸기(68·69의 그림 자체), 대역 인형 그림은 Windows에 없어 현재 그림을 쓴다.
- [x] 배틀 교체 화면의 움직임: 고르기 화면에서는 고른 포켓몬 아이콘이 `HGSSPartyBounce`처럼 체력 비율에 따라 0.2·0.3·0.4초마다 오르내리고, 교체한다 화면에서는 네 모서리 커서가 0.1초마다 0·1·2·1 DS 픽셀씩 바깥으로 맥박친다(`HGSSBattleSubMenuCursor`). 타이머(`TIMER_PULSE`)는 이 화면이 열려 있고 애니메이션이 켜져 있을 때만 돌고, 화면이 바뀌거나 닫히면 끈다. 기절한 포켓몬은 흔들지 않는다.
- [x] 알림 모양(설정 스펙의 알림 행, 2026-12-13 사용자 지적 "아이콘 이미지도 없네"):
  - 토스트 머리글이 `pokeailday.exe`와 빈 아이콘, 본문 그림이 정보 기호였다. `build.rs`가 버전 리소스(`FileDescription` "PokeAIlday")와 앱 아이콘을 exe에 넣는다. 앱 아이콘은 `scripts/make-icon.py`가 macOS `AppIcon.icns`에서 바탕판을 걷어 낸 몬스터볼(16~256px 여덟 크기)이고 `make windows-build`가 만든다. 트레이·창 아이콘도 이것을 쓴다.
  - 본문 그림은 대표 포켓몬 그림을 큰 아이콘 크기에 정수배로 맞춘 것이다(`Bitmap::icon`, `NIIF_USER | NIIF_LARGE_ICON`). 셸이 복사하므로 보낸 뒤 바로 지운다.
  - 검사: `make windows-check` 327개 통과, 두 대상 clippy 통과. VM 기능 점검 129개 통과(첫 실행은 오른쪽 클릭 연쇄 실패 10개, 재실행 통과). 소크 통과: 쉼 3,636 KB·CPU 0%, 작업 CPU 2.59%·+152 KB, 식힘 0%, 핸들 189→188→187, GDI 16 고정(공유 앱 아이콘, 늘지 않음).
  - [x] 2026-12-15 실제 토스트 확인(VM, Windows 11 ARM64): 알림이 하나도 뜨지 않고 있었다. `Shell_NotifyIconW`는 성공했지만 바로 `DestroyIcon`으로 지운 포켓몬 아이콘을 Explorer가 나중에 읽다가 알림을 버렸다(앱 아이콘이나 지우지 않은 아이콘으로는 알림 기록에 들어가고 토스트가 뜬다). 마지막 알림 아이콘 하나를 다음 알림이나 종료 때까지 둔다(`App::balloon_icon`). 아이콘보다 큰 그림은 가운데만 잘렸으므로 최근접 축소로 맞춘다(테스트 `a_large_picture_shrinks_into_the_notification_icon`). 레벨업("펫이 토큰을 먹고 레벨업했어요!")·기술·야생 조우 토스트가 머리글 "PokeAIlday"와 리자드 전체 그림으로 뜨는 것을 화면으로 확인했다.

## 교환·통신 대전 ([스펙](../specs/2026-12-14-windows-trade-and-link-battle.md))

- [x] T1 포켓몬 변환(`link/pokemon.rs`): Windows `PartyPokemon` ↔ macOS `GamePokemon` JSON. 견본은 macOS 테스트 `CrossPlatformFixtureTests`가 `apps/windows/data/fixtures/`에 쓰고(같은 파일과 바이트까지 같은지 macOS도 확인), Windows는 같은 파일로 읽기→변환→다시 쓰기가 필드까지 같은지 확인한다(6종). 모르는 필드는 `other`에 그대로 둔다. 기술 정의는 기계·트레이너 전용 기술까지 있는 `Data::callable`에서 만든다.
- [x] T2 `PokemonLegality`(`link/legality.rs`): macOS가 만든 조작·경계 사례 37개(`legality-cases.json`: HP·IV·성격·특성·노력치·별명·지닌 도구·PP Up·중복·개수·볼트태클·이전 단계와 기계 기술·배울 기술·레벨·능력치 없는 포켓몬 등)를 받아들이고 거절하는 것과 다시 만든 결과가 macOS와 필드까지 같다. 알게 된 차이였던 세이브 쪽 능력치의 노력치 누락(`PartyPokemon::stats`)은 고쳤다: 이제 배틀·macOS `localStats`와 같이 노력치/4를 더한다(`effort_values_count_in_the_save_s_stats_as_on_macos`, 고치기 전에는 실패).
- [x] T3 메시지·세션·세이브 규칙: `TradeMessage` JSON(Swift Codable 모양), `TradeSession`, 막는 조건·지난 교환·차단 목록·교환 진화. macOS `TradeExchangeTests`·`TradeSessionTests`를 옮긴다.
  - [x] 메시지(`link/message.rs`): 교환 13종·대전 14종 줄을 macOS 견본 그대로 읽고 쓴다.
  - [x] 세션(`link/trade.rs`): macOS 세션 테스트 5개(같은 쌍 확인과 바뀐 제시, 거절·취소·끊김, 늦게 온 확인, 양쪽 확인 뒤 취소, 미리보기·볼트태클 핸드셰이크)를 옮겼다.
  - [x] 세이브 규칙(`link/rules.rs`): 막는 조건, 교환 적용(선두의 성장은 `pet`에 둔다)·기록·되돌리기(꽉 찬 파티면 상자로, 상자 휴식 포함), 차단 목록(64개, 자신 제외), 교환 진화 대기와 상대 세이브의 진화 대기 버리기, 전설 포켓몬 중복, 학습장치는 가방에 남기기. macOS 테스트 8개를 옮겼다. 세이브에 `unsettled_trade`·`recent_trade_ids`·`blocked_traders`를 더했다(없으면 쓰지 않는다).
  - 고친 기존 결함: 지닌 학습장치를 `"expShare"`로 비교해(저장 값은 `"exp-share"`) PC에서 놓아주기 막기와 상자 정보의 학습장치 표시가 동작하지 않았다(`storage.rs`, `adventure.rs`).
- [x] T4 전송: dnsapi mDNS 광고·탐색·해석, 길이 붙은 TCP, keepalive, 바쁨 응답. 작업 스레드와 `PostMessageW`. 루프백 왕복 테스트.
  - `link/net.rs`: 연결 하나만 잡고(두 번째 연결은 바쁨 응답 뒤 닫거나 곧바로 닫는다), 4바이트 빅엔디언 길이+JSON, 256 KiB 상한, 연결 10초 제한, Windows keepalive(5초 뒤 2초 간격). accept·connect·읽기·쓰기는 모두 작업 스레드가 한다. 루프백 테스트가 양방향 줄, 바쁨 응답, 끊김, 거부된 연결을 확인한다.
  - `link/mdns.rs`: `<트레이너 UUID>.<서비스>.local`과 TXT(`id`·`name`·`look`, 대전은 `v`)로 광고하고 찾는다. dnsapi 함수는 모두 `GetProcAddress`로 찾는다. TXT는 메시지와 같은 디코딩(UUID·이름 7자·외형)을 거치고, 인스턴스 이름이 카드 ID와 다르면 버린다. 트레이너 카드 디코딩도 macOS처럼 검사한다(`link/message.rs`).
  - 2026-12-14 VM(Windows 11 ARM64, UTM 공유 네트워크)↔호스트 Mac 확인(숨은 `--link-probe` 옵션과 Mac `dns-sd`·파이썬 서버): Mac `dns-sd -B`가 Windows 광고를 찾고 `-L`이 `PETTEST.local.:포트`와 TXT를 돌려준다. Windows가 Mac 광고를 찾아(이름 `MacProbe`→`MacProb`) 연결하고 요청 줄을 보내면 Mac이 받은 JSON이 macOS 모양 그대로이고, Mac의 거절 줄을 Windows가 읽고 끊김을 본다. Mac→Windows 연결은 Windows 방화벽(공용 네트워크)이 막아 시간 초과였고, 그 exe만 들어오기를 허용하자 요청을 읽고 거절로 답했다(규칙은 확인 뒤 지웠다).
- [x] T5 교환 화면과 연출: `TradeCenter`·`HGSSTradeScreen`·`HGSSTradeSequence`, 패널을 닫아도 이어지는 교환과 알림.
  - [x] `link/center.rs`(`TradeCenter`): 입출력 없이 할 일(`Effect`: 보내기·연결·끊기·대기 하나·알림·저장)을 남긴다. macOS `TradeCenterTests` 16개를 메모리 짝 연결로 옮겼다(`center_tests.rs`). macOS의 "저장 실패" 경우는 Windows 저장이 비동기라 없고, 같은 "한쪽만 저장" 상황은 줄을 잃게 해서 확인한다.
  - [x] `ui/trade.rs`(`HGSSTradeScreen`): 목록·신청·답·고르기·끝 화면을 macOS 좌표 그대로 그리고, 키·클릭·마우스 오버가 같은 순서의 대상을 따른다. 커서가 가리키는 포켓몬을 상대에게 미리 보인다. 그림은 작업 스레드가 읽는다(카드 그림·도감 아이콘).
  - [x] 앱 연결(`app/trade.rs`): 교환 상태는 앱이 들고 있어 패널을 닫아도 이어지고, 닫힌 동안 상대의 일은 알림으로 온다. 작업 스레드는 `WM_APP_LINK`로만 알리고, 기다림은 `SetCoalescableTimer` 하나다. 라운지 왼쪽 교환 창구가 이 화면을 연다. 앱을 끄면 상대에게 그만두기를 보내고 광고를 거둔다.
  - [x] 2026-12-14 VM(Windows 11 ARM64): 기능 확인 132개 통과. soak 쉼 4128 KB·핸들 227·GDI 16·CPU 0.1%, 작업 중 개인 메모리 증가 88 KB·CPU 2.442%, 식힘 핸들 219·CPU 0%.
  - [x] 교환 연출(`ui/trade_sequence.rs`, `HGSSTradeSequence`): 7단계 1432프레임(60fps)을 두 화면에 그린다. 몬스터볼은 macOS의 3D 모델(`trade-ball-model.json`, 꼭짓점 792개)과 텍스처를 CPU로 래스터화하고 SceneKit처럼 선형 공간에서 음영을 준다. 그림은 작업 스레드가 읽고, 재생 중에만 16 ms 타이머가 돈다. 애니메이션을 끄면 바로 끝나고, 그림을 읽는 동안과 꺼진 경우에는 한 줄 결과를 보인다. macOS 렌더 19프레임과 비교했다(허용 24): 글이 있는 프레임은 750–940픽셀(글꼴 차이), 나머지는 226픽셀 이하다. 상대 세이브의 EV가 능력치에 들어가지 않던 결함도 고쳤다(`pokemon::stats`, macOS처럼 EV/4).
  - [x] 알림을 누르면 교환 화면이 열린다(`NIN_BALLOONUSERCLICK` → `WM_APP_OPEN_PANEL`).
  - [x] 통신 메뉴(`ui/communication.rs`, `HGSSCommunicationMenu`): 라운지를 끈 메인 메뉴의 통신이 교환·대전 고르기를 열고, 교환 중이면 바로 교환 화면으로 간다(`CommunicationMode.resolved`). macOS 렌더와 같은 배치다. 대전은 B3에서 연결한다.
  - [x] 2026-12-14 VM GUI 교환(Windows 11 ARM64, 통신 → 교환, Mac 쪽은 파이썬 흉내와 `dns-sd`): 신청 → 수락 → 제시 → 확인 → 두 화면 연출 → 세이브에 갸라도스, 한 화면 복귀까지 통과했다. 첫 실행은 Windows 방화벽 대화상자가 mDNS를 막아 실패했고, 테스트 exe만 허용하는 규칙을 넣고 통과했다. 교환 후 개인 메모리 24 MB(연출 그림 포함), 핸들 255. 같은 빌드의 기능 확인 132개 통과, soak 쉼 4064 KB·핸들 226·GDI 16·CPU 0.05%, 작업 중 증가 208 KB·CPU 2.801%, 식힘 4404 KB·핸들 225·CPU 0%.
- [x] T6 실제 교환 확인: VM↔VM 또는 VM↔Mac.
  - [x] 2026-12-14 VM(Windows 11 ARM64)↔호스트 Mac: 숨은 `--trade-probe`(실제 `Center`·연결·mDNS, macOS 견본 이상해씨를 가진 세이브)와 macOS 쪽을 흉내 내는 파이썬(macOS 견본 갸라도스 JSON을 그대로 보냄)이 한 번의 교환을 끝까지 했다: Windows가 Mac 광고를 찾아 신청 → 수락 → 서로 제시 → 같은 쌍 확인(리비전이 맞음) → 저장 알림. Windows 세이브는 갸라도스를 갖고 지난 교환 기록 없이 끝났고, Mac 쪽이 받은 이상해씨 JSON은 macOS 모양이었다.
  - [x] 2026-12-14 실제 macOS 앱과 교환(호스트 Mac의 worktree Debug 빌드를 번들 ID `com.pokeailday.macos.qadebug`·격리 홈으로 띄움, VM은 Windows 11 ARM64): Mac이 신청하고 VM이 수락해 Mac 이상해씨 Lv.5와 VM 리자드 "가ㅋ" Lv.11을 바꿨다. 두 쪽 모두 확인을 누른 뒤 Mac에 "골드가 가ㅋ를 보내왔습니다."가 뜨고, 두 세이브에 받은 포켓몬이 들어갔다. 교환 뒤 VM 개인 메모리 36 MB, 핸들 257, GDI 19.
  - [x] 2026-12-14 실제 macOS 앱과 통신 대전(같은 환경, 싱글·자유): 첫 시도는 1턴 뒤 Mac이 "두 Mac의 대전 결과가 달라 이번 대전은 기록하지 않았어요."를 보였다. 같은 두 파티로 두 엔진을 돌려 비교하니 Rust `pokemon_from`/`pokemon_json`이 `progression`의 `remainingTokens`(가ㅋ 4704)를 버렸다. 견본 파티는 이 값이 없어서 B2가 잡지 못했다. `Fighter.progression_rest`가 프로필과 경험치 이월을 뺀 나머지 progression 필드를 그대로 지니게 고치고(flat으로 레벨을 낮추면 macOS처럼 비운다) 테스트 `progression_fields_survive_the_snapshot`를 더했다. 고친 exe로 다시 하니 두 엔진의 snapshot이 바이트까지 같았고, Mac은 "MAC은(는) 골드에게 이겼다!"·"4 BP를 받았다!"를 보이고 골드 상대 1승 0패·BP 4를 저장했으며, VM 로비는 MAC 상대 0승 1패를 보였다. VM 패널은 매 단계 응답했다. 고친 exe로 VM 기능 확인 132개 통과, soak 쉼 4168 KB·핸들 227·GDI 16·CPU 0.05%, 작업 중 개인 메모리 증가 84 KB·CPU 2.478%, 식힘 4400 KB·핸들 219·CPU 0%.
- [x] B1 digest 견본: macOS `CrossPlatformFixtureTests`가 `apps/windows/data/fixtures/link-battles.json`(9개, 뒤집힌 시점 포함)을 쓴다.
- [x] B2 엔진 동일화: `battle/link.rs`가 견본 9개의 턴별 digest를 바이트까지 같게 만든다.
- [x] B3 `LinkBattleSession`과 대전 코너 화면: `link/battle_center.rs`(macOS `LinkBattleCenterTests` 이식), `ui/link_battle.rs`(로비·신청·답·참가 고르기, 테스트 4개), `app/link_battle.rs`(앱이 들고 있어 패널을 닫아도 이어짐, 바쁨 응답, 알림), 배틀 화면은 `fight::View`를 통신 모드로 쓴다(강제 교체, 기권 확인, 가방 막음, 결과·BP·첫 기록 문구). 트레이너 카드 뒷면에 통신 승패를 채운다.
- [x] B4 실제 대전 확인(2026-12-14, Windows 11 ARM64 VM ↔ 호스트 Mac의 같은 `Center`를 쓰는 탐색 상대): 신청 → 수락 → 참가 → 배틀이 끝까지 돌고 digest가 맞았다. 한 번은 Windows가 1턴에 졌고, 한 번은 상대가 기권해 Windows가 이겼다. 두 쪽 기록이 일치했고 로비 기록 "1승 0패"와 기권·승리·BP·첫 기록 문구를 화면으로 봤다. 배틀 뒤 사설 메모리 24~28 MB, 핸들 259~262, GDI 19. 실제 macOS 앱과의 대전은 호스트 GUI 조작이 필요해 하지 않았다.

- [x] 2026-12-14 남은 항목 마감 검증: `make windows-check` 테스트 464개 통과(2개 무시), 두 대상 clippy 통과. VM(Windows 11 ARM64) 기능 점검 132개 통과. soak 통과: 쉬는 동안 사설 메모리 4,136 KB·CPU 0.099%, 작업 중 CPU 2.445%·사설 메모리 증가 188 KB, 식은 뒤 CPU 0%, 핸들 226→222→222, GDI 16→16→16. 작업 중과 식은 뒤 핸들이 늘지 않았다. 쉬는 동안의 핸들 수(예전 182 안팎에서 226)는 교환·대전 광고와 탐색이 붙은 뒤의 기준값이다. 테스트용 방화벽 규칙 `pettest-trade`는 VM에서 지웠다. 배지 획득 화면·카드 이름 바꾸기·요약 기술 정보·비타민·포인트업은 VM에서 직접 누르지 않았고 단위 테스트로만 확인했다.
