# Desktop 에이전트 작업 감지

Codex Desktop Chat은 확인된 턴의 로컬 유효 토큰을 성장과 조우에 반영한다. 60초 동안 이벤트가 없으면 펫은 쉬되 최근 로그 관측 범위 안에서 해당 턴의 다음 토큰 및 완료를 처리한다. Codex Computer Use 호출은 결과가 돌아오거나 턴이 끝날 때까지 최대 11분 동안 펫을 움직인다.

Claude Desktop Code는 표준 Claude Code 기록이 있는 세션을 기존 경로로 처리한다. 로컬 Claude Work는 앱의 세션별 Claude Code 호환 기록을 같은 방식으로 처리한다. Claude Chat은 최근 입력 및 전면 사용 시간으로 반응과 조우를 처리한다. 실제 토큰 적립에는 로컬 기록에서 턴과 사용량이 확인되어야 한다. 대화 본문과 도구 입출력은 활용하거나 저장하지 않는다.

- [x] 도구 없는 Codex Chat의 지연된 응답 토큰을 적립하고 완료 후 펫을 멈춘다.
- [x] Codex Computer Use를 장시간 감지하고 결과, 취소 및 제한 시간에 따라 종료한다.
- [x] 로컬 Claude Work의 신규 턴과 사용량을 발견하고, 기존 Claude Code와 Desktop 활동 정책을 검증한다.

## 검증

설치된 Codex Desktop의 로컬 기록에서 도구 호출 없이 사용량이 남은 완료 턴 183개와 Computer Use 호출·결과 메타데이터를 확인했다. 로컬 Claude Work 기록에서 SDK 시작 및 토큰 메타데이터를, Claude Desktop Code에서 표준 Claude Code 기록을 확인했다. Claude Chat에서 같은 형식의 토큰이나 백그라운드 응답 상태 이벤트는 확인하지 못했다.

TokenUsageTracking 32개 및 GameSyncClientTests 60개 테스트 통과. Computer Use의 11분 제한 및 취소, 도구 없이 지연된 Codex 응답 토큰, 숨김 경로의 Claude Work 기록을 회귀 테스트로 확인했다. 현재 정책은 [성장과 펫 반응](../../domain/progression.md)과 [활동 기반 조우](../../domain/battle/hgss-probability-policy.md#활동-기반-조우-v6)에 있다.
