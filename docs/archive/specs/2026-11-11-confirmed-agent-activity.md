> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Feature Spec: 확인된 작업 중에만 펫 반응

> Status: Verified
> Last verified against code: 2026-11-11
> Owner: PokeAIlday
> Related plan: [작업 체크리스트](../../plans/2026-11-11-confirmed-agent-activity.md)

앱 실행·전면 전환·시스템 입력은 AI 작업의 증거가 아니다. 사용자 요청에 따라 이 신호로 춤, 동행 XP, 조우 진행을 발생시키지 않는다.

- Claude Code 또는 Codex 로컬 세션의 새 작업 시작을 관측하면 춤을 표시하고, 완료·취소가 관측되면 다음 스캔에서 멈춘다. 동시에 확인된 다른 작업이 있으면 계속 표시한다.
- 춤 상태는 앱 시작부터 별도 작업에서 확인한다. 최근 변경된 Claude Code·Codex 로그의 끝부분을 읽고, 그 뒤에는 추가된 줄을 확인한다. 전체 토큰 집계가 진행 중이어도 새 작업에 반응한다. 관측 사이에 시작과 종료가 모두 기록된 작업은 대기 상태로 표시한다.
- 시작 전 기록, 이미 완료된 턴, 사용량만 추가된 기록은 춤을 시작하지 않는다. 종료 이벤트가 유실된 상태를 무기한 유지하지 않는다. 마지막으로 관측된 턴 기록이 60초 이상 없으면 대기 상태로 복귀한다. 조용한 장기 작업의 반응이 먼저 종료될 수 있다.
- 현재 수집 경로에서 작업 상태를 확인할 수 없는 일반 Claude 및 ChatGPT 대화는 춤을 표시하지 않는다. 로컬 모험은 확인된 Claude Code·Codex 작업에 속하는 토큰으로 성장한다. 저장된 보상은 유지한다.
- 새 권한, 훅 설치, 대화 수집·업로드, 저장 포맷 또는 서버 계약 변경은 없다. 기존 서버 Desktop endpoint는 호환을 위해 유지한다.

기존 앱은 전면 상태와 입력 유휴 시간으로 춤과 보상을 계산했다. 이 Mac의 Codex JSONL에서 작업 시작·완료·취소 이벤트와 턴 ID를 확인했다. 적용 후 README, macOS 조작 가이드, 성장 설명과 관련 제품 문구를 갱신한다.

검증: `make macos-test`, `make web-build`, macOS 앱 빌드 및 로컬 DMG 체크섬 검증 통과. 당시에는 앱 설치·교체나 실제 앱을 열어 보는 검증을 수행하지 않았다.

초기 스캔 지연 수정 검증: TokenUsageTracking 및 GameSyncClientTests 67개 통과. Release 빌드로 사용자 설치본을 교체해 실행했다. 앱을 열고 곧바로 6초 명령을 실행하는 Codex 작업을 요청했다. 전체 사용량 스캔 중에도 펫 화면이 움직였고, Codex 완료 직후 다시 정지한 것을 확인했다.

사용자가 완료 직후 기록된 토큰 반영을 승인했다. 시작·종료 기록에 대응하는 Claude Code·Codex 토큰 증가분을 지급하고, 정상 완료 이후 5초 안에 기록된 마지막 사용량도 포함한다. 앱 종료 중 사용량과 작업을 확인할 수 없는 Claude Code 기록은 로컬 모험의 새 XP에 포함하지 않는다. 기존 성장 공식과 저장 형식을 사용한다.

경험치 연동 검증: TokenUsageTracking 및 GameSyncClientTests 69개와 웹 빌드를 통과했다. 새 설치본에서 Codex 작업 중 춤, 완료 후 정지, XP 3040 → 3041을 확인했다. Claude 및 ChatGPT를 각각 프롬프트 없이 67초씩 열어 둔 구간에서 펫 자세와 XP·토큰·조우 진행이 유지됐다. Claude 구간에는 전면 앱 전환이 있었다.

Claude Code의 사용자·SDK 프롬프트 메타데이터로 작업을 시작하고 최종 응답 또는 종료 기록으로 멈춘다. 도구 결과와 시스템 알림은 독립 작업으로 취급하지 않는다. 응답 ID별 입력·출력 토큰의 증가분과 정상 종료 뒤 5초 이내 마지막 사용량을 집계한다. 프롬프트와 응답 본문은 저장하지 않는다.

Claude Code 설치본 검증: Claude Code 2.1.318에서 실제 7초 Bash 작업의 시작과 완료를 관측했다. 펫 화면은 작업 중 움직이고 정상 종료 뒤 정지했다. 해당 세션의 유효 토큰 41,339개가 저장 카운터에 반영됐고 경험치는 2796 → 2797로 올랐다. 완료 후 추가 사용량과 중복, 1MB 초과 기록은 회귀 테스트에서 검증했다. 추적 및 앱 런타임 테스트 71개, 웹 빌드, Release 빌드가 통과했다.
