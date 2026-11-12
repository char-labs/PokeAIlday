> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Desktop 동행 성장 구현 계획

Spec: [승인 설계](../specs/2026-11-06-desktop-companion-growth.md)

현재 체크아웃의 특성/체육관 변경을 보존한다. 별도 커밋·푸시·앱 실행 없이 수행한다.

- [x] 서버: 전용 typed heartbeat 요청, 일일/연속 관측 상태와 jOOQ 저장, 설정 가능한 순수 인정 정책, 기존 성장 서비스의 직접 XP 경로 및 CLI 억제 연결. 계정 잠금·영수증·동일 트랜잭션 사용.
- [x] macOS: 순수 관측 상태기와 NSWorkspace/유휴 관찰 어댑터. 기존 2초 스캔과 서버 동기화에 연결, 잠금/유휴/오류 시 기준점 재설정. UI 동행 안내.
- [x] 계약/웹 안내/현재 도메인 문서 갱신. 서버 단위·DB 통합, macOS 단위·build, 계약/스타일 검사. 검증 후 스펙에 결과 기록.

## 검증 기록

- Desktop 정책/DB 통합 + ApiSourceArchitectureTests + MultiDeviceActivityIntegrationTest: 24개 통과(실패·스킵 0). 병렬 재전송, 직접 XP의 레벨업/진화, 토큰 활동 억제, 일일 예산, 전체 트랜잭션 rollback 포함.
- macOS PetDomain 61개 통과 및 서명 없는 PokeAIlday build 통과. 실제 앱 실행 없이 설치된 Claude/ChatGPT Info.plist에서 식별자를 확인했고 ChatGPT의 `com.openai.codex` 변형도 지원한다.
- contract-lint/layout-check/web-build, 이번 작업 소유 Kotlin 파일의 ktlintCheck, diff 및 문서 링크 검사 통과.
- 전체 API 188개 실행에서는 테스트에 남긴 fully-qualified type(이번 작업)을 수정 후 재검증했다. 별도 체육관 작업으로 active catalog가 v5가 된 반면 EncounterProgressIntegrationTest는 v4를 기대하여 실패했다. 해당 작업의 의도를 변경하지 않았다.
- 최초 전체 lint는 GymCommandIntegrationTest의 진행 중 스타일 오류로 실패했다. 이번 작업 범위의 스타일 검사는 별도로 통과했다.
- 병렬 작업의 빌드 출력 충돌을 피하려고 API build와 Xcode DerivedData를 /tmp의 작업 전용 경로로 분리했다. 제품 빌드 설정은 변경하지 않았다.

## Desktop·터미널 병행 재현 (2026-11-06)

실제 앱/터미널을 띄우지 않고 임시 JSONL 파일·가상 시간·실제 PostgreSQL을 사용했다. Orca/tmux 이름은 테스트 디렉터리의 구분이며 이 프로그램을 실행했다는 의미가 아니다.

- `DesktopTerminalCoexistenceTests`: Desktop 활성과 동시에 Claude 부모 1,000, 하위 에이전트 500, Codex 2,000 토큰을 append하여 총 3,500 토큰/35 credit 전부 수집. Desktop 춤 상태 유지, 동행 시간 credit 0, 재스캔·outbox 재시작 후 중복 없음.
- `AgentActivityWindowTests.terminalSwitchKeepsCliDanceWhileCompanionCreditIsSuppressed`: Desktop에서 터미널로 전환해도 새 CLI 사용량에 따른 4초 활동 창 유지. 사용량 없는 상태에서는 활동 창 만료. Desktop 복귀 시 춤은 다시 활성화하지만 cooldown 중 시간 보상은 없음.
- `DesktopActivityIntegrationTest`: Desktop 1 XP 후 독립 CLI source 두 개를 병렬 제출해 2 XP 추가. Desktop 추가 heartbeat 및 CLI 재전송으로 XP가 늘지 않음. 120초 억제 종료 뒤 연속 Desktop 활동으로 1 XP 재개. 동일 서버 저장본의 경험치 1599 → 1600 → 1602 → 1603을 검증.
- TokenUsageTracking 12개, PetPresentation 64개, Desktop DB 통합 4개 및 `make api-lint` 통과. diff 검사 통과.

범위: 같은 macOS 사용자에서 설정된 로컬 Claude Code/Codex 로그 루트에 기록되는 활동. 일반 터미널 명령, 원격 SSH/컨테이너 안에서만 생성되는 로그, CLI가 아직 사용량을 기록하지 않은 실행 중 구간은 자동 측정 보장 범위가 아니다. Desktop은 전면 활성·유휴 신호를 사용하므로 백그라운드 응답 자체를 감지하지 않는다. 지연 로그와 과거 Desktop 보상의 완전한 사후 중복 제거도 보장하지 않는다.
