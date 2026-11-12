> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Desktop 동행 성장

> 현재 macOS 앱의 춤과 전면 앱 기반 보상은 [2026-11-11 작업 반응 정책](2026-11-11-confirmed-agent-activity.md)을 따른다. 아래 내용은 이전 정책이며, 서버 호환 동작과 기존 저장값은 보존한다.

Status: Verified (feature automated checks; repository-wide unrelated failures recorded in plan)
Last verified against code: 2026-11-06

사용자 승인: AI와 함께 작업하면 반응하고 성장하는 펫. Desktop 활동 XP도 기존 XP와 합산하여 레벨업·진화에 사용하며 방치 제한·일일 상한을 적용한다. 정확한 Desktop 토큰 측정이나 생성 상태 감지는 주장하지 않는다.

## 정책

- Claude Desktop(`com.anthropic.claudefordesktop`), ChatGPT(`com.openai.chat`, 이 Mac에서 확인한 배포 변형 `com.openai.codex`)의 전면 활성 상태와 시스템 입력 유휴 시간만 로컬 관찰한다. 대화·키 입력 내용·화면·창 제목은 읽거나 저장하지 않는다. 접근성 권한을 요구하지 않는다.
- 60초 유휴, 잠금/비활성 로그인 세션, 절전, 앱 전환 시 활동 중단. 활성일 때 동행 춤 표시. 실제 답변 생성 여부는 알 수 없다.
- 2초 관측, 최대 15초 간격 heartbeat. 서버는 동일 계정/기기의 연속 heartbeat 사이 경과 시간과 클라이언트 활동 시간 중 작은 값만 인정한다. 최초 요청은 기준점이며 45초 초과 단절·다른 기기·날짜 변경은 새 기준점. 한 요청의 최대 인정 시간 30초.
- 초기 정책은 60초당 1 XP, UTC 일일 60 XP. 서버 ConfigurationProperties로 조정한다. 토큰을 조작하거나 가상 토큰을 만들지 않고 기존 성장 진행에 직접 XP를 더한다. 기존 토큰 XP의 무상한 정책은 유지한다.
- CLI 양수 사용량 관측 후 로컬 120초, 서버에서 CLI 신규 credit 접수 후 120초 동안 Desktop 지급을 중단하고 부분 시간을 버린다. 여러 Desktop 기기는 계정 단위 잠금/공유 기준점으로 시간 중복을 방지한다. 과거/지연 CLI 로그의 발생 시각을 현재 계약으로 확인할 수 없어 완전한 사후 시간 중복 제거는 보장하지 않는다.
- 온라인 로그인 및 activity sync 필요. 실패/절전/재시작 시간을 모아 소급 지급하지 않는다. heartbeat 재전송은 영수증으로 멱등 처리한다. 서버 확정값만 UI에 반영한다.
- 일반 전투/PvP 중 성장 지급은 보류하지 않고 수집을 중단한다. 전투 종료 후 기준점부터 다시 시작한다. Desktop XP는 레벨·진화·기술 학습에 적용한다. 후속 승인된 [야생 조우 정책](2026-11-06-frequent-wild-encounters.md)에 따라 인정된 활동 시간은 조우 게이지에도 반영한다.
- 로컬 활동 신호는 서버가 실제 사람의 작업임을 증명할 수 없다. 서버 시간 검증·계정 상한으로 남용 영향을 제한하며 조작 불가능하다고 홍보하지 않는다.

## 수용 기준

서버 일일 상한/자정/연속 시간/초기·단절/다기기/CLI 억제/중복 요청/트랜잭션 저장, 기존 성장·진화·기술 경로 재사용을 검증한다. Swift 순수 관측 상태기로 유휴·전환·절전 상당 시간 점프·CLI 억제를 검증한다. 실제 펫 앱은 실행하지 않고 테스트 및 build를 사용한다. 기존 미지원 안내는 정확한 토큰 미측정과 동행 XP 지원을 구분한다.

## 구현 경로 및 검증 경계

- `DesktopActivityTracker`는 관측 상태만 관리하며 `DesktopActivityMonitor`는 macOS 활성 앱·유휴 시간·세션/절전 알림을 전달한다. `GameSyncClient`가 기존 인증·세이브 수용 경로로 heartbeat를 전송한다.
- `DesktopActivityPolicy`/`DesktopActivityService`/`DesktopActivityRepository` 및 V17은 서버 시간 기반 일일 예산을 유지한다. `ActivityGrowthService.applyDirectXp`가 기존 레벨/진화/기술 학습 처리를 공유한다. 회원탈퇴 시 활동 카운터도 삭제한다.
- 관측 상태기·정책 및 실제 PostgreSQL 통합 검증을 수행한다. 실제 Claude/ChatGPT 앱을 열어 bundle ID, OS별 유휴/잠금 신호를 수동 검증하는 것은 사용자의 앱 실행 금지에 따라 수행하지 않는다. 응답 생성 감지나 접근성 읽기는 이 구현 범위가 아니다.

검증 결과: [구현 계획의 검증 기록](../plans/2026-11-06-desktop-companion-growth.md). 실제 앱 실행·배포·커밋/푸시는 수행하지 않았다.

2026-11-06 추가 검증: Desktop/CLI 병행 수집·펫 반응·서버 경험치 합산·중복 억제·cooldown 후 재개 재현 테스트 통과. 재현 환경과 정확한 범위는 구현 계획의 “Desktop·터미널 병행 재현” 기록을 따른다.
