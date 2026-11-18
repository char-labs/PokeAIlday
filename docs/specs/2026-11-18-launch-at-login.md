# Change spec: 로그인할 때 자동 실행

Status: Implemented; 릴리즈 빌드에서 실제 등록·재부팅 확인 남음
Owner: char-yb
Approval: 2026-11-18 사용자 결정: "스타터 선택 직후로 하고 이벤트도 기록해줘. 사용자에게 묻지 않고 등록하면 macOS가 '로그인 항목이 추가됨' 알림을 직접 띄워주도록 하여 자동 반영해줘."
Current contract: [macOS 조작](../guides/macos-controls.md), [macOS privacy](../operations/macos-privacy.md)

## Change and acceptance

재부팅하거나 다시 로그인하면 펫이 자동으로 켜지게 한다.

- 플레이어에게 스타터가 생기는 순간 `SMAppService.mainApp`으로 로그인 항목에 등록한다. 묻지 않으며, macOS가 "로그인 항목이 추가됨" 알림을 직접 띄운다.
- 이미 스타터가 있는 기존 사용자는 이 버전을 처음 실행할 때 같은 방식으로 한 번 등록된다.
- 등록은 설치마다 한 번만 시도한다. 사용자가 **시스템 설정 → 일반 → 로그인 항목**에서 끄면 앱은 다시 켜지 않는다. 앱 안의 별도 스위치는 두지 않는다.
- 마운트된 DMG처럼 읽기 전용 위치에서 실행 중이면 등록하지 않고 시도한 것으로 치지도 않는다. 업데이트로 응용 프로그램 폴더에 옮겨진 사본이 등록한다. Debug 빌드는 등록하지 않는다.
- 분석이 켜진 빌드는 `login_item_registered` 이벤트를 한 번 보낸다. 속성은 `loginItemStatus`(`enabled`, `requiresApproval`, `failed`) 하나다.

## Constraints and open decisions

- 개인정보: 새 식별자나 경로를 보내지 않는다. [macOS privacy](../operations/macos-privacy.md)에 기록했다.
- 로그인 항목 등록은 사용자 동의 없이 켜는 결정이다. macOS 알림과 시스템 설정의 끄기가 유일한 통제 수단이다.

## Evidence and completion

- `LoginItemTests`: 스타터 전·읽기 전용 위치에서는 등록하지 않고, 한 번 등록한 뒤에는 다시 등록하지 않는다. `AnalyticsValueLabelTests`: 상태 값 한국어 라벨.
- 남은 확인: 서명된 릴리즈 빌드를 `/Applications`에서 실행해 macOS 알림, 시스템 설정 표시, 재부팅 후 자동 실행을 확인한다.
