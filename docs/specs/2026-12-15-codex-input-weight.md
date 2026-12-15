# Change spec: Claude·Codex 적립을 캐시 설정과 무관하게 맞추고 로컬 성장 1.8배·조우 기준 30,000으로

Status: Implemented
Owner: 사용자
Approval: 2026-12-15 사용자 요청("codex, gpt 사용 시 야생 출현이 더 빠른 느낌… 원인특정하고 수정") 뒤 "Codex 입력 가중치" 선택, "동일한 비율로 되게끔… 둘 다 터미널 켜서 동일한 프롬프트 넣고 입/출력 토큰 비교해서 비율 맞춰서" 요청, "사용자마다 cache creation 옵션에 따라 또 정책이 달라질 수도 있는데… 사용자의 cache creation 옵션도 추적해서 비율맞게 진행" 요청, 입력 제외로 진행이 느슨해질 우려에 "조우 기준 낮추기… 2배보다 살짝 느리게 배율 낮춰서… 대표 펫이 토큰량에 따라 경험치를 먹는 정책도 고려해서 수정 반영" 요청, 이어서 조우 기준을 "30000으로 바꿔줘" 요청
Current contract: [성장과 작업 반응](../domain/progression.md), [활동 기반 조우 v6](../domain/battle/hgss-probability-policy.md#활동-기반-조우-v6)
Related plan: 없음

## Change and acceptance

같은 작업을 해도 Codex가 Claude보다 야생 조우 게이지와 토큰 XP를 약 두 배 빨리 채웠다.

원인: 두 도구 모두 "캐시에서 읽지 않은 입력 + 출력"을 셌는데, 입력이 어느 필드에 들어가는지가 캐시 설정에 따라 달라진다. Claude Code는 새 입력 거의 전부를 캐시에 써서(`cache_creation_input_tokens`) `input_tokens`가 호출당 1–3에 그쳤고, Claude는 사실상 출력만 적립했다. Codex는 캐시 미적중 입력 전부를 적립했다. 같은 이유로 Claude 캐시를 끈 사용자(`input_tokens`에 프롬프트 전체가 들어감)나 캐시 적중을 보고하지 않는 Codex 제공자는 매 호출 프롬프트 전체를 적립했다. 캐시 유지시간(5분/1시간)에 따라 캐시를 다시 쓰는 양도 달라진다.

변경: 캐시 설정을 추적하는 대신, 캐시 설정이 바꾸지 못하는 값만 센다.

- Claude: 출력(`output_tokens`)만 센다. 응답 ID별 중복 제거는 그대로다.
- Codex: 출력 + (이번 호출의 프롬프트 크기 − 직전 호출의 프롬프트 크기) ÷ 3(내림). 프롬프트 크기는 캐시 여부와 상관없는 `last_token_usage.input_tokens`다. 직전 호출을 모르면(세션의 첫 호출, 앱이 기록 중간부터 읽은 경우) 출력만 센다. 대화가 압축돼 프롬프트가 줄면 0을 더한다. 누적 합계가 그대로인 중복 사용량 줄은 새 호출로 치지 않는다.

1. Codex 세 호출(프롬프트 25,000 / 31,000 / 34,000, 출력 150 / 100 / 60)은 캐시 적중을 보고하든, 중간에 캐시가 만료되든, 캐시 필드가 없든 모두 3,310을 적립한다(`LocalTokenUsageReaderTests.codexEarnsOutputAndAThirdOfConversationGrowthWhateverTheCache`).
2. Claude 응답(출력 300)은 캐시를 켰을 때(`input_tokens` 2, `cache_creation` 50,000)와 껐을 때(`input_tokens` 50,000) 모두 300을 적립한다(`claudeEarnsOnlyOutputWithOrWithoutItsCache`).
3. 조우 게이지와 토큰 XP는 모두 이 적립값(`AgentActivityReader.confirmedTokens`)을 쓰므로 함께 바뀐다.
4. 로컬 모험은 유효 토큰을 1.8배로 쓴다. 대표 펫의 토큰 경험치는 유효 토큰 1개를 1.8개로 넣고(`TrainerGame.localTokenBoostPercent`), 야생 조우 기준은 40,000에서 30,000(300 credit, 약 1.33배 빠름)으로 낮춘다. 처음에는 22,000(220 credit)으로 정했으나 사용자가 30,000으로 바꿨다. 300 credit은 5의 배수라 Desktop 활동 300초가 게이지를 소수점 손실 없이 채운다. 레벨 5 스타터는 유효 토큰 1,000개로 진행도 1점과 남은 800을 얻고, 200개를 더 쓰면 1점을 더 얻는다(`LocalSinglePlayerTests.localTokensGrowTheActivePokemonNineFifthsAsFast`). 유효 토큰 29,999에서는 조우가 없고 30,000에서 생긴다(`encounterThresholdCooldownAndNoDuplicateGrowth`).
5. 성장 v3의 비용식(`1000 × 레벨² / 25`), Desktop 활동 조우 시간(300초)과 Desktop XP, 라운지 무료 회복 토큰 기준, 보존된 온라인 경로의 토큰 XP와 조우 기준(75 credit)은 바꾸지 않는다.

바꾸지 않는 것: 화면의 원시 토큰 합계(`LocalTokenUsageReader.readObservation`)와 온라인용 활동 출처 크레딧. 기존 세이브의 레벨·경험치. 기존 세이브의 조우 게이지 credit은 그대로 이어서 쌓인다.

## Constraints and open decisions

- ÷3은 이 Mac의 기록으로 맞춘 값이다. 사람마다 모델·작업 종류가 달라 정확히 같지는 않다.
- 이 Mac의 7일 기록 기준 조우 간격(활동 시간): Claude 약 12분 → 약 9분, Codex 약 14분 → 약 10.5분. 토큰 경험치는 1.8배 빨라진다.
- Claude 입력을 세지 않게 되어, 캐시를 켠 Claude 사용자의 적립은 호출당 1–3토큰 줄어든다(7일 기록에서 1분당 8토큰).
- 격리 홈으로 띄운 Debug 앱은 실행 중인 Claude 본체 프로세스에 `CLAUDE_CONFIG_DIR`이 없어 실제 `~/.claude`를 찾지 못한다. 실기 확인에서는 격리 홈의 `.claude`를 실제 폴더로 링크한다. 설치본은 기본 홈이 실제 폴더라 해당하지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence:
  - 2026-12-15 Orca 터미널 두 개에서 Claude Code(Opus 5.5)와 Codex CLI(GPT-6.3-Astra medium, v0.177.4)에 같은 읽기 전용 프롬프트를 넣었다. 한 세션에서 3턴, 새 세션 첫 턴을 두 번 더 했다. 5턴 합계: Claude 출력 32,150, Codex 출력 10,125, Codex 프롬프트 증가 79,321. 두 쪽을 같게 하는 증가분 가중치는 0.28.
  - 같은 날 이 Mac 최근 7일 기록, 세션별 활동 1분당: Claude 출력 3,271(프롬프트 증가 11,037, 캐시 쓰기 20,841, 입력 8), Codex 출력 1,138(프롬프트 증가 5,007, 캐시 미적중 입력 6,599). 같게 하는 가중치는 0.43. 처음에는 세션 구분 없이 "어느 세션이든 활동한 분"으로 쟀는데, Claude는 여러 세션·서브에이전트가 동시에 돌아 1분당 값이 부풀었다.
  - 두 근거의 오차가 위아래로 비슷한 1/3로 정했다. Codex/Claude는 7일 실사용 0.86배, 같은 프롬프트 1.14배다.
  - 이 변경의 첫 단계(Codex 새 입력 2/5, 캐시 적중 0인 호출 제외)는 Debug 앱 실기로 확인했다. 세이브의 `processedTokens` 증가가 같은 시간 기록 파일별 계산과 정확히 일치했고, 게이지 0에서 Codex 적립이 기준(39,911)을 넘은 11:36:11.553 직후인 11:36:11.583에 야생 포켓몬 조우가 생겼다. 적립 경로와 조우 생성 경로는 이번 단계에서 바꾸지 않았다.
  - `TokenUsageTracking` 스킴 87개 테스트 통과. 새 테스트 2개(인자 5건)는 수정 전 모두 실패했다. 기존 테스트의 기대값은 출력만 센 값으로 바꿨고(Claude 입력 제외, Codex 첫 호출은 출력만), Codex 기록 2개(`onlyCreditsConfirmedTurnUsageIncludingItsFinalRecord`, `aCodexTurnResumesAfterSleepOnlyWhenItsWorkContinues`)는 `last_token_usage.input_tokens`에 호출의 프롬프트 전체가 들어가도록 고쳐 원래 기대값을 유지했다.
  - 최종 규칙 실기(같은 날, 새로 빌드한 Debug 앱, 격리 홈의 `.claude`를 실제 폴더로 링크, 설치판 세이브 사본): 새 Codex 세션과 새 Claude 세션에 같은 읽기 전용 프롬프트를 한 번씩 넣었다. 세이브 `processedTokens` 증가는 Codex 구간 5,704, Claude 구간 9,670이었다. 같은 시간의 기록 파일을 새 규칙으로 계산한 값과 정확히 같았다(새 Codex 세션 5,704, 새 Claude 세션 3,657, 같은 시간에 돈 다른 Codex 세션 2개 2,166·3,847).
  - `PetDomain` 스킴 727개 테스트 통과. 1.8배 테스트 2개는 수정 전 실패를 확인했다. 조우 게이지 테스트 4개는 300 credit 기준으로 기대값을 바꿨다.
  - `GameSyncClientTests` 스킴(앱 테스트) 98개 통과. 토큰 경험치 분석 이벤트 4개는 1.8배 값으로, Desktop 조우 시간 1개는 300 credit 게이지 값으로, 혼합 조우 1개는 토큰을 기준의 절반(15,000)으로 바꿨다. Codex Desktop 최종 사용량 테스트는 세션 첫 호출이 출력만 적립하므로 출력을 600으로 올려 경험치 1점을 확인한다.
  - 밸런스 점검(실제 사용자 조우·성장 분포와 개발자 Mac 흉내): 너무 빠르지 않아 30,000과 1.8배를 유지한다. Codex를 주로 쓰던 사용자는 이전 배포보다 느려진다([점검 기록](../qa/2026-12-15-token-balance-review.md)).
- Verification scope/date and skipped checks: 2026-12-15 단위 테스트, Debug 앱 실기(적립 반영). 1.8배 경험치와 30,000 조우 기준은 단위 테스트로만 확인했다. 최종 규칙으로 게이지를 다시 0부터 채워 조우를 띄우지는 않았다. 조우 생성은 바꾸지 않은 경로로, 첫 단계 규칙에서 기준을 넘은 직후 조우가 생기는 것을 확인했다. 캐시를 끈 Claude(`DISABLE_PROMPT_CACHING`)나 캐시를 보고하지 않는 Codex 제공자는 실제로 돌려 보지 않았고, 해당 기록 형식을 넣은 단위 테스트로 확인했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [성장과 작업 반응](../domain/progression.md), [활동 기반 조우 v6](../domain/battle/hgss-probability-policy.md#활동-기반-조우-v6).
- Unresolved follow-ups and their active destination: 배포 뒤 Mixpanel 조우 분포 확인과 배포 문구는 [점검 기록](../qa/2026-12-15-token-balance-review.md#배포-뒤-확인할-것)에 둔다.
