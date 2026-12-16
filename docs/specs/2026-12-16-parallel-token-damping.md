# Change spec: 병렬 작업의 토큰 적립을 분당 6,000 넘는 부분부터 절반으로

Status: Implemented
Owner: 사용자
Approval: 2026-12-16 사용자 요청("이런 케이스인 사람들이 생각보다 좀 있어… 절충안이 필요해") 뒤 분당 감쇠안에서 "넘는 부분은 1/2로 진행", 조우 게이지는 "1/2 임에도 체감 차이가 거의 없으면 같이 적용" 선택
Current contract: [성장과 작업 반응](../domain/progression.md)
Related plan: 없음

## Change and acceptance

세션 여러 개에서 서브에이전트를 많이 띄우면 적립이 동시에 도는 흐름 수에 비례해 늘었다. 3세션 × 서브에이전트 8개(흐름 24개, 흐름당 1분 출력 약 3,271)를 가정하면 레벨 5 → 30이 약 2.5시간, 5 → 50이 약 19시간이었다.

변경: Claude와 Codex를 합친 적립 토큰을 사용량 기록의 시각으로 1분씩 나눈다. 1분 안의 처음 6,000개는 그대로, 넘는 부분은 절반만 센다(`TokenRateDamper`). 한 분에 몇 번에 나눠 읽어도 그 분의 합계에 같은 식을 적용하므로 읽는 묶음과 순서에 따라 값이 달라지지 않는다.

1. 같은 분에 Claude 출력 5,000과 Codex 5,000, 다음 분에 Claude 3,000이면 11,000을 적립한다(6,000 + 4,000 ÷ 2, 그리고 3,000)(`LocalTokenUsageReaderTests.parallelWorkEarnsHalfPastSixThousandTokensAMinute`).
2. 세션 하나(1분 약 3,300)는 문턱 아래라 바뀌지 않는다. 문턱은 세션 두 개 정도의 평균이다.
3. 감쇠한 값(`AgentActivityReader.confirmedTokens`)을 토큰 경험치와 야생 조우 게이지가 함께 쓴다. 위 가정에서 경험치는 1분 약 14만에서 약 7.6만으로(5 → 30 약 4.6시간, 5 → 50 약 35시간) 느려진다. 조우 게이지(30,000)는 약 43초에 차서 3분 쿨다운이 여전히 간격을 정하므로 조우 체감은 같다.
4. 로컬 1.8배, 성장 v3 비용식, 조우 기준 30,000, 쿨다운, Desktop 활동 조우, 화면의 원시 토큰 합계는 바꾸지 않는다. 일일 상한은 두지 않는다.

## Constraints and open decisions

- 6,000과 1/2은 이 Mac의 7일 Claude 평균으로 정한 값이다. 모델·작업 종류에 따라 세션 하나가 문턱을 넘는 분도 있다(긴 출력이 몰린 분).
- 세션 2~3개를 서브에이전트 없이 쓰는 사용자(1분 약 1만)는 적립이 약 20% 줄고, 조우 간격이 약 3분에서 약 3.8분으로 늘 수 있다.
- 분 기록은 최근 30분만 남긴다. 사용량은 턴 시작 뒤 몇 분 안에만 적립되므로 지운 분이 다시 늘지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: 2026-12-16 `TokenUsageTracking` 스킴 88개 통과. 감쇠를 빼면 새 테스트가 실패하는 것을 확인했다.
- Current contracts/docs updated: [성장과 작업 반응](../domain/progression.md)
- Remaining verification or archive blocker: 실제 앱에서 병렬 작업 중 적립을 보지 않았다.
