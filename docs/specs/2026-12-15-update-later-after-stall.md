# Change spec: 업데이트 중에는 "나중에"를 숨기고, 오래 걸리면 다시 보이기

Status: Implemented (2026-12-16 테스트, 실제 업데이트 화면 확인 남음)
Owner: char-yb
Approval: 2026-12-15 사용자 — 0.3.14 → 0.3.15 업데이트의 "설치 파일을 준비하고 있습니다" 화면에 눌러도 닫히지 않는 **나중에**가 보인다는 제보("아직도 '나중에' 버튼이 뜨는데?") 뒤 그 단계에서는 버튼을 숨겼고, 이어서 "시간이 지나도 업데이트가 안되면 '나중에'버튼을 띄우도록 진행" 요청. 60초와 누르면 취소하는 동작은 같은 날 구현하며 정했다. 같은 날 따로 받은 요청 "업데이트중에는 '나중에' 버튼이 없도록… 너무 오래 걸렸을때는 '나중에'버튼이 기존 위치에 활성화"를 2026-12-16 사용자가 이 방식으로 합치기로 정했다("로컬 방식으로 진행하자"): 내려받기 중에도 숨기고 기다림 문구를 보인다.
Current contract: [macOS 앱 업데이트 운영](../operations/app-updates.md)

## Change and acceptance

1. 선택 업데이트를 내려받는 중(`downloading`), 다운로드 검증(`validating`)과 설치 파일 준비(`extracting`) 중에는 **나중에**·**닫기**를 보이지 않고, Esc도 닫지 않는다. **다운로드 취소**는 그대로 보인다. 검증·준비 중에는 지금까지 버튼이 보였지만 `AppUpdateCoordinator.dismiss()`가 아무것도 하지 않았다.
2. 같은 단계가 60초 동안 바뀌지 않으면(`AppUpdateDisplayState.stalled`) **나중에**를 원래 자리에 다시 보인다. 내려받기는 받은 바이트가 늘어도 처음 시작한 때부터 잰다. 다음 단계로 넘어가면 60초를 새로 잰다.
3. 다시 보인 **나중에**를 누르면 진행 중인 업데이트를 취소하고(`engine.cancel()`) 화면을 닫으며, 그 빌드를 나중에로 기억한다([빌드마다 한 번](2026-12-04-update-later-once-per-build.md)). 숨기기만 하면 압축 해제가 끝난 뒤 게임 중에 앱이 다시 시작될 수 있어서 취소한다.
4. 업데이트가 진행되는 동안(내려받기부터 설치까지) 진행 막대 아래에 "금방 끝나요! 조금만 기다려 주세요."(영어: "This won't take long. Hang tight!")를 보인다.
5. 업데이트 확인(`checking`), 필수 업데이트, 게임 상태 저장(`preparing`)·설치(`installing`)의 버튼은 바뀌지 않는다.

Non-goals: 멈춘 뒤 다른 안내 문구, 진행률 표시, 이미 배포된 0.3.15 이하 빌드(이 변경이 들어간 빌드부터 적용).

## Constraints and open decisions

- 60초는 32MB DMG의 검증·압축 해제가 보통 몇 초 안에 끝나는 데서 넉넉히 잡은 값이다. 실제 사용자 분포는 재지 않았다.
- 취소 뒤 Sparkle이 늦게 압축 해제를 마치면 콜백이 끊겨 있어 설치로 넘어가지 않는다. 같은 실행 중 다시 **업데이트**를 누를 때 Sparkle 세션이 아직 끝나지 않았으면 실패 안내가 나올 수 있다.
- 분석 이벤트는 바꾸지 않는다. 멈춘 뒤 취소는 기존 취소·닫기처럼 이벤트 없이 끝난다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AppUpdateCoordinatorTests.laterIsHiddenWhileTheUpdateRuns`(1), `aStalledUnpackOffersLaterAndCancels`(2·3, 멈춤 표시를 빼면 실패), `aLongDownloadOffersLaterAndCancels`(내려받기의 2·3, 2026-12-16), `HGSSVisualAuditTests`의 `ko-/en-app-update-downloading.png`(4). AppUpdates 스킴 28개, `ButtonKeyboardReachTests`·`HGSSVisualAuditTests` 57개 통과(2026-12-15).
- Verification scope/date and skipped checks: Debug 앱은 업데이트를 확인하지 않아 실제 업데이트 화면은 보지 않았다. 다음 릴리스 때 설치본에서 업데이트하며 1을 확인한다. 2·3은 실제로 멈춘 업데이트를 만들지 않아 테스트로만 확인했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 앱 업데이트 운영](../operations/app-updates.md).
- Unresolved follow-ups and their active destination: 실제 업데이트 화면 확인은 이 스펙에 남긴다.
