# Change spec: 업데이트 검증·설치 파일 준비가 멈추면 "나중에"를 다시 보이기

Status: Implemented (2026-12-15 테스트, 실제 업데이트 화면 확인 남음)
Owner: char-yb
Approval: 2026-12-15 사용자 — 0.3.14 → 0.3.15 업데이트의 "설치 파일을 준비하고 있습니다" 화면에 눌러도 닫히지 않는 **나중에**가 보인다는 제보("아직도 '나중에' 버튼이 뜨는데?") 뒤 그 단계에서는 버튼을 숨겼고, 이어서 "시간이 지나도 업데이트가 안되면 '나중에'버튼을 띄우도록 진행" 요청. 60초와 누르면 취소하는 동작은 같은 날 구현하며 정했다.
Current contract: [macOS 앱 업데이트 운영](../operations/app-updates.md)

## Change and acceptance

1. 선택 업데이트의 다운로드 검증(`validating`)과 설치 파일 준비(`extracting`) 중에는 **나중에**·**닫기**를 보이지 않고, Esc도 닫지 않는다. 지금까지는 버튼이 보였지만 `AppUpdateCoordinator.dismiss()`가 이 두 단계에서 아무것도 하지 않았다.
2. 같은 단계가 60초 동안 바뀌지 않으면(`AppUpdateDisplayState.stalled`) **나중에**를 다시 보인다. 검증에서 설치 파일 준비로 넘어가면 60초를 새로 잰다.
3. 멈춘 뒤 **나중에**를 누르면 다운로드 중 **나중에**처럼 진행 중인 업데이트를 취소하고(`engine.cancel()`) 화면을 닫으며, 그 빌드를 나중에로 기억한다([빌드마다 한 번](2026-12-04-update-later-once-per-build.md)). 숨기기만 하면 압축 해제가 끝난 뒤 게임 중에 앱이 다시 시작될 수 있어서 취소한다.
4. 필수 업데이트, 게임 상태 저장(`preparing`)·설치(`installing`)는 바뀌지 않는다.

Non-goals: 멈춤 안내 문구, 진행률 표시, 이미 배포된 0.3.15 이하 빌드(이 변경이 들어간 빌드부터 적용).

## Constraints and open decisions

- 60초는 32MB DMG의 검증·압축 해제가 보통 몇 초 안에 끝나는 데서 넉넉히 잡은 값이다. 실제 사용자 분포는 재지 않았다.
- 취소 뒤 Sparkle이 늦게 압축 해제를 마치면 콜백이 끊겨 있어 설치로 넘어가지 않는다. 같은 실행 중 다시 **업데이트**를 누를 때 Sparkle 세션이 아직 끝나지 않았으면 실패 안내가 나올 수 있다.
- 분석 이벤트는 바꾸지 않는다. 멈춘 뒤 취소는 기존 취소·닫기처럼 이벤트 없이 끝난다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AppUpdateCoordinatorTests.laterIsOfferedOnlyWhileItCanClose`(1, 수정 전 컴파일 실패), `aStalledUnpackOffersLaterAndCancels`(2·3, 멈춤 표시를 빼면 실패). AppUpdates 스킴 28개, `ButtonKeyboardReachTests`·`HGSSVisualAuditTests` 57개 통과(2026-12-15).
- Verification scope/date and skipped checks: Debug 앱은 업데이트를 확인하지 않아 실제 업데이트 화면은 보지 않았다. 다음 릴리스 때 설치본에서 업데이트하며 1을 확인한다. 2·3은 실제로 멈춘 업데이트를 만들지 않아 테스트로만 확인했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 앱 업데이트 운영](../operations/app-updates.md).
- Unresolved follow-ups and their active destination: 실제 업데이트 화면 확인은 이 스펙에 남긴다.
