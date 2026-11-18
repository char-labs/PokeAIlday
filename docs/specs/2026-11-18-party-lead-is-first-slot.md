# Change spec: 파티 1번 칸을 대표로

Status: Implemented; 실제 앱 조작 확인 남음
Owner: char-yb
Approval: 2026-11-18 사용자 선택(B안): 원작처럼 파티 1번 칸이 대표이고, 1번이 기절하면 다음으로 살아 있는 포켓몬이 대신 나간다. [순서 바꾸기 명세](2026-11-15-party-reorder.md)의 "대표는 따로 고르고, 대표로 정하기는 순서를 바꾸지 않는다" 결정을 대체한다.
Current contract: [로컬 싱글 플레이](../domain/local-single-player.md), [macOS 조작 · 파티와 대표 펫](../guides/macos-controls.md#파티와-대표-펫)

## Change and acceptance

지금은 대표(`activeID`)를 파티 순서와 따로 저장한다. 그래서 배틀 중 교체나 기절 뒤 대신 나간 포켓몬이 그대로 대표로 남는다(2026-11-18 피드백: 잉어킹 대표 → 파이리로 교체해 승리 → 다음 배틀도 파이리). HGSS에는 대표 값이 따로 없고, 파티 순서상 첫 번째로 살아 있는 포켓몬이 나간다. 이 규칙을 따른다.

- 배틀 밖에서 대표(데스크톱 펫, 다음 배틀에 나가는 포켓몬)는 항상 **파티 순서상 첫 번째로 살아 있는 포켓몬**이다. 모두 기절했으면 1번 칸이다.
- 1번이 기절해 있으면 2번이, 2번도 기절해 있으면 3번이 대신 나간다. 1번이 어떤 방법으로든 회복되면(휴식, 포켓몬센터, 전멸 후 회복, 상처약·부활 아이템) 자동으로 다시 대표가 된다. 파티 순서는 바뀌지 않는다.
- 배틀 중 교체와 기절 교대는 지금처럼 그 배틀에서만 효과가 있다. 배틀이 어떤 경로로 끝나도 위 규칙으로 대표를 다시 정한다.
- **대표 펫으로**(파티 메뉴, 상세 화면 버튼, `A` 키)는 그 포켓몬을 1번 칸과 맞바꾼다(순서 바꾸기와 같은 동작, 연출 없이). 기절한 포켓몬과 배틀 중에는 지금처럼 나오지 않는다.
- 순서 바꾸기로 기절한 포켓몬을 1번 칸에 둘 수 있다. 이때는 다음으로 살아 있는 포켓몬이 대신 나간다(지금은 "대표는 그대로").
- PC에 맡기기·놓아주기·포획으로 파티가 바뀌어도 같은 규칙으로 대표가 정해진다.
- 파티 화면의 대표 표시는 지금 실제로 나가는 포켓몬에 붙는다.

Non-goals: 서버 권한 모드의 대표 동기화(현재 앱은 로컬 전용), 원작에 없는 "대표 고정" 옵션, 순서 바꾸기 연출 변경.

## Constraints and open decisions

- 저장 형식은 바꾸지 않는다. `activeID`는 그대로 저장하되 배틀 밖에서는 파티 순서에서 다시 계산한 값과 항상 같게 맞춘다.
- 기존 세이브 이전: 불러올 때 배틀 중이 아니고 저장된 대표가 살아 있는데 "첫 번째로 살아 있는 포켓몬"이 아니면, 그 포켓몬을 첫 번째로 살아 있는 칸과 한 번 맞바꿔 사용자가 보던 대표를 유지한다. 규칙이 지켜지는 세이브에서는 아무것도 바꾸지 않으므로 여러 번 실행해도 결과가 같다.
- 진행 중인 배틀이 저장된 세이브는 배틀이 끝날 때 규칙을 적용한다.
- 2026-11-18에 추가한 `BattleState.leadID` 복원 처리(커밋·배포 전)는 이 규칙으로 대체하고 제거한다.
- 분석 이벤트는 새로 보내지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `BattleLeadRestorationTests`(교체한 포켓몬으로 승리·도망 뒤 1번 복귀, 1번 기절 시 다음 칸이 나가고 휴식 뒤 1번 복귀, 대표 펫으로 고르기가 1번 칸과 맞바꿈, 이전 세이브의 대표를 앞 칸으로 옮김), `PartySwapTests`를 새 규칙으로 갱신.
- Verification scope/date and skipped checks: 2026-11-18 PetDomain 407개, GameSyncClientTests 60개 통과. PetPresentation 540개 중 이번 변경과 무관한 `bagUsesTheOriginalPocketIconsAndMachineArtwork` 1개 실패(로컬 가방 그림 에셋 미설치). 실제 앱 조작은 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [로컬 싱글 플레이](../domain/local-single-player.md), [macOS 조작](../guides/macos-controls.md#파티와-대표-펫), [순서 바꾸기 명세](2026-11-15-party-reorder.md)에 대체 표시.
- Unresolved follow-ups and their active destination: 실제 앱에서 배틀 교체 뒤 대표 복귀와 대표 펫으로 고르기 확인.
