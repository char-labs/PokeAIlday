# Change spec: macOS 14 교환·대전 로비의 방화벽 안내

Status: Implemented
Owner: 사용자
Approval: 2026-12-14 사용자 요청("로컬 네트워크 설정은 14 sonoma 대상으로 앱 UI 내부에서 설정가이드를 짧게 줘야할 거 같아") 뒤 "Wi‑Fi+방화벽 안내"(문구·**설정 열기** 포함) 선택
Current contract: [로컬 모험](../domain/local-single-player.md)
Related plan: 없음

## Change and acceptance

로컬 네트워크 권한은 macOS 15에서 생겼다. macOS 14에는 그 권한도 설정 화면도 없어서, 로비의 권한 안내("개인정보 보호 및 보안 > 로컬 네트워크")와 **설정 열기**는 macOS 14에서 뜨지 않는다. macOS 14에서 근처 연결을 막을 수 있는 것은 다른 Wi‑Fi와 macOS 방화벽이다.

1. macOS 14에서 교환·대전 로비에 상대가 없으면(찾는 중) "근처에 교환(대전)할 수 있는 트레이너가 없어요. 같은 Wi‑Fi인지, 시스템 설정 > 네트워크 > 방화벽에서 PokeAIlday 연결이 허용됐는지 확인해 주세요."를 보이고, **설정 열기**와 **돌아가기**를 둔다.
2. **설정 열기**는 방화벽 항목이 보이는 시스템 설정 > 네트워크를 연다. macOS 14.8.7에서 방화벽 하위 화면으로 바로 가는 링크는 없었다.
3. macOS 15 이상은 지금과 같다(찾는 중에는 같은 Wi‑Fi 안내, 권한 거부면 로컬 네트워크 안내와 **설정 열기**).

같은 변경에서 게임 패널 모서리 커서를 고쳤다: macOS 14에서도 모서리에는 macOS 창 모서리와 같은 대각선 크기 조절 커서가 나온다(공개 API가 없어 AppKit의 비공개 커서를 쓰고, 없으면 좌우 커서로 돌아간다).

바꾸지 않는 것: 연결 방식, 방화벽 상태 감지(앱이 방화벽 설정을 읽거나 바꾸지 않는다), macOS 15 이상의 문구.

## Constraints and open decisions

- 방화벽이 켜져 있지 않아도 macOS 14에서는 상대가 없을 때 같은 안내가 나온다. 앱이 방화벽 상태를 읽지 않기 때문이다.
- 비공개 커서는 App Store 배포가 아니어서 심사 제약이 없다. 이름이 사라지면 이전 커서로 돌아간다.

## Evidence and completion

- Targeted checks and acceptance evidence: `HGSSVisualAuditTests.tradeScreenRendersTheListTheRequestAndTheOffers`(macOS 14 안내 렌더 `trade-firewall`, 찾는 중에 **설정 열기**가 macOS 14에만 있고 권한 거부에는 그대로인지). 한국어·영어 렌더에서 세 줄 문구와 버튼이 상자 안에 들어간다.
- Verification scope/date and skipped checks: 2026-12-14 macOS 14.8.7 VM에서 `x-apple.systempreferences:com.apple.Network-Settings.extension`이 방화벽 항목이 있는 네트워크 설정을 여는 것, 비공개 대각선 커서 두 개가 있는 것(macOS 27에도 있음)을 확인했다. 두 Mac 사이의 실제 연결, macOS 14 앱 안에서 로비와 커서를 보는 확인은 하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [로컬 모험](../domain/local-single-player.md) 근처 교환 단락.
- Unresolved follow-ups and their active destination: macOS 14 앱 안에서 로비 안내와 모서리 커서 실기 확인.
