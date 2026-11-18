# Change spec: 파티 순서 바꾸기

Status: Implemented; 실제 앱 조작 확인 남음. 대표 결정(대표는 따로 고르고 "대표로 정하기"는 순서를 바꾸지 않음, 기절한 포켓몬이 1번 칸에 와도 대표 유지)은 [1번 칸 대표 명세](2026-11-18-party-lead-is-first-slot.md)로 대체됐다.
Owner: char-yb
Approval: 2026-11-15 사용자 요청(포켓몬 순서 바꾸기, 원작 하트골드 UX 흐름·UI 재현, 디자인 시스템 절충)과 선택: 대표 포켓몬은 지금처럼 따로 고르되, 순서를 바꿔 1번 칸으로 온 포켓몬은 대표가 된다.
Current contract: [macOS 조작 · 파티와 대표 펫](../guides/macos-controls.md#파티와-대표-펫), [HGSS 인터페이스](../design/hgss-interface.md)

## Change and acceptance

원작 흐름(pret/pokeheartgold `party_menu.c`, `party_context_menu.c`, `msg_0300`)을 따른다.

- 파티 목록에서 포켓몬을 클릭하거나 `Enter`를 누르면 상세 화면 대신 HGSS 선택 메뉴가 열린다. 메뉴 항목은 원작 필드 메뉴 순서인 **능력 보기 · 순서 바꾸기 · 그만두기**다. 원작의 도구·필드 기술 항목은 이 앱에 없는 기능이라 넣지 않는다. 안내 문구는 "{포켓몬}을(를) 어떻게 할까요?"다.
- **순서 바꾸기**를 고르면 고른 칸에 교체 표시가 남고, 안내 문구가 "어디로 이동할까요?"(원작 "Move to where?")로 바뀐다. 다른 칸을 고르면 두 칸이 바뀐다. 같은 칸을 다시 고르거나 `Esc`/`B`, 돌아가기를 누르면 아무것도 바꾸지 않고 "포켓몬을 선택해 주세요."로 돌아간다.
- 바꾸는 연출은 원작과 같다. 왼쪽 열 카드는 왼쪽으로, 오른쪽 열 카드는 오른쪽으로 16단계에 걸쳐 화면 밖으로 밀려났다가, 두 카드가 화면 밖에 나간 순간 순서를 바꿔 저장한 뒤 같은 방향에서 제자리로 되돌아온다(원작은 그림 데이터를 이때 바꾸고 파티 데이터는 끝에 바꾼다). 움직임 감소 설정에서는 연출 없이 바로 바꾼다.
- 기절한 포켓몬도 원작처럼 순서를 바꿀 수 있다. 배틀 중에는 메뉴에 순서 바꾸기가 나오지 않는다.
- 순서를 바꿔 1번 칸으로 온 포켓몬이 기절하지 않았으면 대표 포켓몬(데스크톱 펫)이 된다. 기절했으면 대표는 그대로다. 상세 화면의 "대표로 정하기"는 순서를 바꾸지 않는 기존 동작을 유지한다.
- 순서는 파티 표시, 기절 뒤 다음 포켓몬 선택, 관장전 교대 목록에 그대로 반영된다.

Non-goals: 드래그 앤드 드롭 순서 변경, 도구 지니기, 필드 기술, 서버 동기화 명령(현재 앱은 로컬 전용이다).

## Constraints and open decisions

- 순서는 기존 로컬 저장(`TrainerGame.pokemon` 배열 순서)에만 저장한다. 저장 형식은 바뀌지 않아 마이그레이션이 없다.
- 순서 바꾸기는 분석 이벤트를 새로 보내지 않는다.
- 원작 효과음(`SEQ_SE_DP_POKELIST_001`)은 기존 오디오 보류 정책에 따라 넣지 않는다.
- 원작 교체 표시의 팔레트 7 색은 확인하지 못했다. 이 앱은 기존 선택 테두리와 구분되는 교체 표시를 디자인 시스템 색으로 그린다.
- 한국어 원문은 확인하지 못했다. 문구는 영어 원문의 의미 번역이다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PartySwapTests`(나중 칸 교체 시 대표 유지, 건강한 포켓몬이 1번 칸으로 오면 대표 변경, 기절 포켓몬은 이동만, 같은 칸·없는 포켓몬·배틀 중 무시). `GymBattlePresentationTests.partySwitchShowsTheContextMenuSourceMarkAndSlideOffsets` 렌더링(선택 메뉴, 출발 칸 표시, 좌우 슬라이드)과 번역 키 검사.
- Verification scope/date and skipped checks: 2026-11-15 PetDomain 356개, PetPresentation 487개, GameSyncClientTests 51개 통과, Release 앱 빌드 성공. 사용자 저장 데이터를 바꾸지 않으려고 실제 앱에서의 클릭·키보드 조작과 연출 속도는 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 조작](../guides/macos-controls.md#파티와-대표-펫), [HGSS 인터페이스](../design/hgss-interface.md).
- Unresolved follow-ups and their active destination: 실제 앱 조작 확인, 원작 팔레트 7 색과 한국어 원문 대조.
