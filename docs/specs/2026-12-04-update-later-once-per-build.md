# Change spec: 선택 업데이트 "나중에"를 빌드마다 한 번만

Status: Implementing
Owner: char-yb
Approval: 사용자 요청 "앱 알림이 계속 반복적으로 발생되지 않도록 해줘" (2026-12-04)
Current contract: [macOS 앱 업데이트 운영](../operations/app-updates.md)

## Change and acceptance

선택 업데이트 안내에서 **나중에**를 누른 빌드는 앱을 다시 실행해도 자동으로 다시 띄우지 않는다. 지금까지는 닫은 빌드를 메모리에만 기억해서 실행할 때마다 같은 안내가 떴다(Mixpanel: 0.2.13 사용자에게 `app_update_shown` 반복, 2026-11-30~12-03).

- 나중에 누른 빌드는 재실행 뒤 자동 확인에서 보이지 않는다.
- 더 새 빌드가 피드에 올라오면 한 번 다시 보인다.
- **설정**·**계정**의 **업데이트 확인**(수동)은 닫은 빌드도 보여 준다.
- 필수 업데이트는 이 기억과 상관없이 항상 보인다.

Non-goals: 기간 기반 재알림, 이미 배포된 0.3.4 이하 빌드의 동작 변경(이 변경이 들어간 빌드부터 적용).

## Constraints and open decisions

닫은 빌드 번호 하나만 `UserDefaults`(`app-update-dismissed-build`)에 남긴다. 외부 전송 없음.

## Evidence and completion

- Targeted checks: `AppUpdateCoordinatorTests.laterStaysClosedAfterRelaunchUntilANewerBuild`, AppUpdates 스킴 25개 통과(2026-12-04).
- Skipped: 실제 앱에서 재실행 확인은 다음 릴리스 검증 때.
- Current contract updated: `docs/operations/app-updates.md`.
