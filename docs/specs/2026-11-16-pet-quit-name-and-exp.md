# Change spec: ⌘Q 종료와 펫 이름·경험치 바

Status: Implemented
Owner: char-yb
Approval: 2026-11-16 사용자 요청 — ⌘Q로 앱 종료(게임 패널을 쓰는 중이거나 펫을 클릭한 상태), 펫 아래 가운데 작은 이름과 경험치 바, 우클릭 메뉴로 각각 보이기/숨기기, 경험치가 오를 때 애니메이션
Current contract: [macOS 조작 · 창 위치와 크기](../guides/macos-controls.md#창-위치와-크기)

## Change and acceptance

- ⌘Q로 앱을 종료한다. 게임 패널이나 펫 창이 키 입력을 받는 동안(패널 조작 중, 펫을 클릭한 직후)만 동작한다. 다른 앱이 앞에 있을 때는 가로채지 않는다. 한글 입력 상태에서도 같은 물리 키(Q)로 동작한다. 종료 동작은 우클릭 **종료**와 같다(2026-11-18 사용자 요청으로 메뉴 이름을 "앱 종료"에서 "종료"로 바꿈).
- 펫을 클릭하면 펫 창이 키 창이 된다(앱을 활성화하지 않음). 그래서 패널을 닫은 뒤에도 펫을 클릭하면 ⌘Q를 받을 수 있다.
- 포켓몬이 있으면 펫 아래 가운데에 작은 이름을, 그 아래에 경험치 바를 표시한다. 이름표는 펫 창 바닥이 아니라 스프라이트의 보이는 발(가장 아래 불투명 줄) 바로 밑에 붙고, 창 밖으로 넘칠 때만 스프라이트를 그만큼 올린다(2026-11-16 사용자 피드백: 이름과 바가 너무 아래에 있음). 메뉴 이름은 **경험치 표시**다. 이름은 닉네임, 없으면 현재 언어의 종 이름이다([닉네임 명세](2026-11-16-pokemon-nickname.md)).
- 우클릭 메뉴에 체크 표시가 있는 **이름 표시**와 **경험치 표시** 항목을 추가한다. 둘 다 기본값은 켜짐이고 이 Mac에만 저장한다(`pet-shows-name`, `pet-shows-experience`).
- 경험치 바는 배틀 HUD와 같은 비율(현재 레벨 안의 진행률)을 쓴다. 경험치가 오르면 0.6초 동안 차오르고, 레벨이 오르면 끝까지 찬 뒤 0부터 다시 찬다. 다른 포켓몬으로 바뀌거나 경험치가 줄면 애니메이션 없이 바로 표시한다. 움직임 감소 설정에서는 애니메이션하지 않는다. Lv.100은 비어 있고, 진화 대기 중에는 배틀 HUD처럼 가득 찬다.

Non-goals: 레벨 숫자 표시, 펫 창 크기 변경, 메뉴 막대의 종료 항목.

## Constraints and open decisions

설정은 로컬 UserDefaults에만 저장하고 분석 이벤트로 보내지 않는다. 이름·바는 펫 창 안(144pt 기준)에 겹쳐 그리며 펫 크기(⌘+/⌘−)에 맞춰 함께 커진다. 이름 위치를 위해 스프라이트를 조금 위로 올린다. 펫 창이 키 창이 되면 펫을 클릭한 직후의 키 입력은 이전 앱으로 가지 않는다(사용자 요청의 의도).

## Evidence and completion

- Targeted checks and acceptance evidence: `PetNameplateTests`(⌘Q 판별: 한글 입력·Caps Lock 포함, 다른 수식키·다른 키 제외 / 레벨 경계를 넘는 바 비율과 정지 시 HUD 비율 / 이름표가 발 아래에 붙고 넘칠 때만 스프라이트를 올림 / 맞춤·확대 뒤 가장 아래 불투명 줄 기준 발 위치), `PetDisplayPreferencesTests`, `DesktopPetWindow` 테스트, 앱 빌드. 전체 PetPresentation 506개·PetDomain 371개·GameNotifications 8개·DesktopPetWindow 3개 통과(2026-11-16). 앞서 실패하던 `HGSSVisualAuditTests.everySummaryPageKeepsEvolutionFooterAndMetadataInsideCanvas`는 코드 문제가 아니라 rebase 뒤 `make private-assets`를 다시 하지 않아 원작 그래픽이 빠진 것이었고, 복원 뒤 통과한다.
- Verification scope/date and skipped checks: 2026-11-16 실제 앱(QA 프로필)에서 이름표 표시, 우클릭 메뉴의 **이름 표시**·**경험치 표시** 토글과 설정 저장, 게임 패널과 펫 창 양쪽에서 ⌘Q 종료, 배틀 승리 뒤 경험치 바 증가를 확인했다. 경험치 트윈 중간 프레임은 캡처하지 못했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 조작 가이드](../guides/macos-controls.md#공통-조작)
- Unresolved follow-ups and their active destination: 없음.
