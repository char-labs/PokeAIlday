> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 첫 포켓몬 온보딩과 연결 상태

Status: Verified — 사용자가 승인한 UX 후속 P1 네 항목 구현 및 자동 검증 완료.

Last verified against code: 2026-11-06

Plan: [구현 체크리스트](../plans/2026-11-06-first-pokemon-onboarding.md)

## 승인 범위와 동작

- 빈 파티의 첫 화면에 새 모험/기존 모험 불러오기를 제공한다. 기존 모험 확인은 GET과 로그인만 수행하며 빈 게임의 업로드 및 활동 활성화를 하지 않는다. 로그인·복원 확인 중 새 스타팅 확정을 막는다. 저장본 선택은 기존 명시적 충돌 처리와 서버 권한 검증을 유지한다.
- 스타팅 확정 후 획득 확인과 CLI/Desktop 활동 차이, 로그인·나중에 진행할 수 있는 안내를 제공한다. 안내 대상 UUID를 로컬에 보관하고 완료/나중에 선택 시 지운다. 기존 파티 사용자에게 소급 표시하지 않으며 다른 저장본을 불러오면 해당 UUID가 없는 안내는 폐기한다.
- 로컬 저장, 연결 확인, 동기화 대기, 연결 완료, 충돌을 typed 상태로 구분한다. 실패 시 현재 화면 안에서 이유와 계정 이동/다시 확인/닫기를 제공한다. 자동 동기화의 동일 오류로 반복해서 화면을 가리지 않는다. 재시도는 저장/연결 확인이며 게임 명령을 새 ID로 재실행하지 않는다.
- 스타팅 확인창은 좌우 방향키로 함께하기/다시 고르기를 선택하고 Enter로 실행한다. 마우스와 키보드의 선택 표시를 통일하며 Esc/B 안내와 접근성 선택 상태를 제공한다. 기존 중복 확정 방지를 유지한다.

## 경계

서버 API·게임 정책·로그 수집·계정 권한 변경 없음. 스타팅은 관동 세 종과 현재 생성 규칙을 유지한다. UI는 DS 256×192 논리 해상도/도트 체계를 유지한다. 앱 직접 실행 및 임의 커밋·푸시는 하지 않는다. P2 연출/hover/효과음 개선은 제외한다.

## 검증

상태 테스트: 빈 파티 복원 확인 게이트, 재시도/충돌/서버 없음, 안내 대상 소멸 및 완료, 확인창 좌우/Enter/취소/중복 확정. offscreen 렌더: 첫 진입·획득 안내·오류·충돌·확인 버튼 포커스. 관련 macOS 테스트와 앱 빌드, diff 및 문서 링크 검증. 실제 OAuth·네트워크 복원·VoiceOver는 앱 직접 실행 없이 검증할 수 있는 범위를 구분하여 기록한다.

## 문서 영향

macos-controls, 스타팅 원 스펙, P1/P2 후속 목록, docs 인덱스를 갱신한다.

## 구현과 검증 근거

- 첫 진입 `AdventureChoicePanel`은 새 모험/기존 모험/나중에를 제공한다. `AdventureOnboardingPolicy`와 `canChooseStarter`로 복원·충돌·작업 중 생성을 막는다. 저장소가 비어 있는 로컬 토큰 기준점은 서버 업로드 작업을 만들지 않는다.
- `inspectExistingSave`의 GET-only 복원, 서버 저장의 명시적 선택, 실패·잘못된 응답 후 재실행 시 업로드 차단 및 성공 재시도는 hostless `GameSyncClientTests`의 모의 URLSession 테스트로 검증했다. 실제 사용자 Keychain 대신 임의 테스트 키와 별도 UserDefaults를 사용하며 앱 진입점을 실행하지 않는다.
- `first-pokemon-guide-id`의 대상 개체 검사와 폐기, 네 가지 스타팅 차단 조건, 확인 버튼 좌우 포커스·취소·단일 확정은 상태 테스트로 검증했다. 첫 파티 생성 후 안내를 연결하고 기존 사용자에게는 안내 UUID를 생성하지 않는다.
- 현재 패널은 typed `GameConnectionPhase`, 설명, 계정 이동/다시 확인/닫기를 제공한다. 반복된 동일 자동 오류는 같은 phase 전환을 만들지 않아 재표시하지 않는다. 명시적 사용자 명령 실패는 `connectionIssue`로 표시한다. 확인 중에도 닫기는 가능하며 데이터 확인 게이트는 해제되지 않는다.
- `make macos-test`: 전체 168개 통과(동기화 클라이언트 3, DesktopPetWindow 2, PetDomain 62, TokenUsageTracking 12, PetPresentation 76, AppUpdates 8, GameNotifications 5). `/tmp/onboarding-macos-final.log`.
- 마지막 문구/닫기 처리 변경 후 PetPresentation 76개 재검증 통과. `/tmp/onboarding-presentation-final.log`.
- 앱 unsigned 빌드 통과: `/tmp/onboarding-app-final.log`. `make layout-check`, `git diff --check`, 변경 문서 내부 링크 검사 통과.
- `docs/generated/hgss-audit/onboarding-*.png` 및 `starter-confirm-back.png`를 생성했다. 진입·획득 안내·충돌·확인창 포커스 렌더를 검사했으며 최종 온라인 조건 문구 렌더도 확인했다. 출력은 Git 제외 경로다.
- 실제 OAuth 브라우저, 서버 저장 복원, 마우스/키보드/VoiceOver의 앱 실사용은 수행하지 않았다. 사용자 요청에 따라 앱 직접 실행 금지를 유지했고, 모의 네트워크·상태 테스트·offscreen 렌더로 검증 범위를 한정한다. 서버 API·DB를 변경하지 않아 서버 테스트는 실행하지 않았다.
