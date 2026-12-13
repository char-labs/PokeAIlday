# XP와 진행 도메인 규칙

## 현재 로컬 성장 계약

- 싱글플레이 성장·조우·전투·포획은 앱에서 판정·저장한다. 서버에서 싱글플레이 XP를 다시 계산하지 않는 책임 경계는 [온라인 책임 명세](../specs/2026-11-09-client-server-responsibilities.md)와 [ADR-0002](../adr/0002-local-game-and-online-services.md)를 따른다. 온라인 활성화나 동기화 A/B 선택을 뜻하지 않는다.
- [승인된 성장 v3](../specs/2026-11-05-token-growth-v3.md): 내부 진행도 1점당 비용은 `1000 × 성장 계산 레벨² / 25` 토큰, 레벨당 진행도 100점, 최대 레벨 100이다. 일일 XP 상한은 없고 소량 잔여 토큰을 저장한다. 진화 대기 중 XP도 계산 레벨에 반영하며 같은 사용량을 배치 크기와 무관하게 처리한다. 기존 레벨·경험치·보유품을 초기화하지 않는다.
- 포켓몬 정보의 누적 경험치와 다음 레벨까지의 경험치는 해당 종의 HGSS 성장표를 따른다. 대표 펫이 토큰으로 성장하면 같은 표의 경험치가 증가한다. 배틀 보상 1은 누적 경험치 1이며, 토큰과 배틀을 번갈아도 같은 레벨에서 얻은 세부 경험치를 보존한다.
- 스타터 확정 전 사용량은 소급하지 않는다. 앱이 실행 중 시작을 확인한 Claude Code·Codex 작업의 유효 토큰 증가분을 로컬 모험에 반영한다. 과거 저장된 XP/조우 진행은 보존한다.
- Codex 입력에서 캐시 입력을 제외하고 출력을 더한다. Claude는 입력·출력 증가분을 응답 ID별로 중복 제거한다. Codex Desktop Chat도 로컬 턴과 사용량 이벤트가 있으면 동일하게 처리한다. Claude Desktop Code와 로컬 Work는 해당 세션의 Claude Code 형식 기록을 읽는다. 일반 ChatGPT 대화와 Claude Chat은 확인 가능한 로컬 사용량이 없어 토큰 XP를 지급하지 않는다. 웹·클라우드에서 실행한 Claude Code·Codex 작업(Claude 앱의 클라우드 세션, claude.ai/code, Codex Cloud)도 이 Mac에 기록이 없어 지급하지 않는다. 계정 사용률(%)은 채팅 사용량과 섞여 클라우드 작업만 가를 수 없어 쓰지 않는다([변경 기록](../specs/2026-12-07-cloud-usage-share.md)). 원본 대화 본문은 저장하지 않는다.
- 전투 승리 XP는 기존 토큰 성장과 별도로 [로컬 전투 경험치 계약](local-single-player.md#배틀-경험치와-능력-변화-피드백)을 따른다. 타당한 단일 변경의 검증 범위와 한계는 이력/QA에 보존한다.

코드 근거: `PetProgression.apply`, `AgentActivityReader`, `TokenUsageStore`의 로컬 분기. 과거의 “컨텍스트당 2,000 XP” 설명은 성장 v3 이전 설명이며 현재 계산식으로 사용하지 않는다. 이 정리는 승인된 v3와 현재 소스를 대조한 문서 수정이다; 게임 코드를 변경하거나 검증을 재실행한 것으로 표시하지 않는다.

## 확인된 작업과 펫 반응

- 로컬 펫은 확인된 Claude Code·Codex 작업과 로컬 턴 기록이 있는 Desktop 세션에 반응한다. ChatGPT·Codex Desktop을 전면에 열어 둔 상태만으로는 춤추지 않는다. Claude Desktop의 전면 활성과 전용 Computer Use 보조 프로세스 신호도 춤을 표시하며, 보조 프로세스 신호는 세션 단위로 적용한다. 야생 조우는 지원 Desktop 앱의 전면 활성 시간을 별도로 인정한다. [로컬 조우 기준](battle/hgss-probability-policy.md#활동-기반-조우-v6).
- Claude Code/Codex의 새 작업 시작에 반응하고 완료·취소 뒤 CLI 반응을 종료한다. 다른 확인된 병렬 작업이나 Desktop 활성 상태가 있으면 계속 움직인다. 시작 전/이미 완료된 턴이나 사용량 기록만으로 새 춤을 시작하지 않는다.
- 전체 사용량 스캔과 별개로 최근 로그 끝부분과 추가 줄을 확인한다. 마지막 턴 관측이 60초 이상 없으면 대기로 복귀한다. 단, 확인된 Claude 도구 또는 Codex Computer Use 호출은 결과가 없으면 최대 11분까지 반응을 유지하고, 그 안에 도구가 반환되면 새 관측으로 친다([변경 기록](../specs/2026-11-17-agent-activity-tool-wait.md)). 사용자에게 질문하거나 계획 승인을 기다리는 호출(Claude `AskUserQuestion`·`ExitPlanMode`, Codex `request_user_input`)은 작업이 아니므로 그 세션은 답이 올 때까지 바로 정지하고, 답을 새 관측으로 쳐서 재개한다([변경 기록](../specs/2026-11-17-agent-activity-user-wait.md)). Claude Code 상태 파일(`~/.claude/sessions`, Orca 프로필마다 쓰는 `~/Library/Application Support/orca/claude-profiles/*/home/sessions` 포함)이 사용자 입력 대기(`waiting`, 권한 승인 포함)로 표시한 세션도 작업 중으로 치지 않는다([변경 기록](../specs/2026-11-17-agent-activity-permission-wait.md)). 완료·취소되지 않은 Codex 턴이 백그라운드로 띄운 명령은 기록상 실행 중이고 그 프로세스(그 호출 동안 시작된 `codex` 프로세스의 자식)가 살아 있는 동안 시간 상한 없이 반응을 유지한다. 종료가 기록되거나 프로세스가 사라지면 기존 규칙을 따른다. Codex 명령은 다음 턴까지 이어져도 열린 턴이 있으면 신호가 된다. Claude 백그라운드 Bash(`run_in_background`로 띄운 명령, 시간 제한이나 서브에이전트 180초 상한에 걸려 백그라운드로 옮겨진 명령 모두)는 턴이 끝난 뒤에도 그 작업의 알림이 올 때까지, 그 호출 동안 시작된 그 세션 Claude 프로세스(상태 파일이 없으면 `claude` 프로세스)의 자식이 살아 있으면 반응을 유지한다. Claude 명령은 그 명령의 출력 파일을 연 프로세스로 확인한다. 프로세스를 볼 수 없는 Claude Work는 알림이 오거나 11분이 지날 때까지 기록만으로 반응한다. 앱 실행 전에 시작된 명령도 첫 확인에서 기록을 더 깊이 읽어 찾고, 반응하되 적립하지 않는다. 명령이 끝나 시작된 Claude 알림 턴(`task_notification`)은 프롬프트처럼 춤추고 적립한다. `/loop`·예약 깨우기로 시작한 Claude 턴(`turnOrigin: scheduled`)과 다른 세션이 보낸 메시지로 시작한 턴(`peer`)도 같다([변경 기록](../specs/2026-12-13-scheduled-turn-activity.md)). 개발 서버·로그 따라가기·앱 직접 실행처럼 끄기 전까지 계속 도는 명령은 Claude·Codex 모두 작업으로 치지 않는다([변경 기록](../specs/2026-11-27-service-commands-not-work.md)). 프로세스는 부모·이름·시작 시각만 확인한다([Codex 변경 기록](../specs/2026-11-23-codex-background-command.md), [Claude 변경 기록](../specs/2026-11-23-claude-background-command.md)). 그보다 조용한 장기 작업(도구 없이 60초 넘게 이어지는 긴 응답 등)은 먼저 정지할 수 있다. Codex는 마지막 관측 후 11분 안에 확인된 같은 턴의 후속 토큰도 반영한다. 완료·취소되지 않은 Claude 턴은 기록이 다시 이어지면 그 시점부터 다시 반응한다(2026-11-17 수정: 이전에는 다음 프롬프트까지 멈춰 있었다; `AgentActivityToolWaitTests.aTurnThatWentQuietRevivesWhenItsTranscriptContinues`). Claude 백그라운드 서브에이전트는 Agent 호출이 바로 반환돼 메인 턴이 끝나도, 서브에이전트 기록(사이드체인)과 그 결과를 넘겨받은 턴(`origin.handback`)으로 춤을 유지한다. 이 위임 작업의 사용량도 적립하고, Codex(CLI·ChatGPT 앱) 서브에이전트는 자기 기록으로 같은 규칙을 따른다. 서브에이전트는 끝을 기록하지 않아 마지막 기록 뒤 최대 60초 더 움직일 수 있다([변경 기록](../specs/2026-11-20-subagent-activity.md)). 이미지를 붙인 프롬프트처럼 한 번에 읽는 양(512KB)보다 긴 기록 줄도 64MB까지는 끝까지 읽어 턴 시작으로 친다(2026-11-29 수정: 이전에는 건너뛰어 그 턴 내내 정지했다; `AgentActivityLargeRowTests`). 또한 관측 사이에 시작·완료된 짧은 작업은 대기로 표시할 수 있다.
- 정상 완료 뒤 5초 이내 최종 사용량은 해당 작업에 포함한다. 도구 결과·시스템 알림을 독립 사용자 작업으로 세지 않는다. 앱 종료 중 사용량이나 작업 증거가 없는 기록을 로컬 모험의 새 XP로 지급하지 않는다.
- 로그 본문·원시 CLI 로그를 업로드하지 않으며 이 계약은 새 훅·권한·서버 API·저장 형식 변경을 요구하지 않는다.

승인·실행 증거: [확인된 작업 변경 기록](../archive/specs/2026-11-11-confirmed-agent-activity.md). 화면 표현과 기절 시 제한은 [조작 가이드](../guides/macos-controls.md), 전투/조우·저장 경계는 [로컬 모험](local-single-player.md)을 따른다.

## 보존된 서버 호환 경로

이전 Desktop 전면/유휴 기반 성장, 활동 크레딧/epoch 및 서버 재계산은 [이행 전 서버 경로](../architecture/server-and-sync.md)의 호환 동작이다. 현재 기본 로컬 모험이나 새 온라인 목표 정책으로 해석하지 않는다. [이전 동행 성장 기록](../archive/specs/2026-11-06-desktop-companion-growth.md)의 한계와 당시 검증은 그대로 보존한다. 승인되지 않은 새 동기화 방식이나 개인정보 전송 범위를 추가하지 않는다.
