# XP와 진행 도메인 규칙

- 스타팅 선택 직후 Claude Code·Codex 기준점을 기록하며, 선택 전 사용량은 XP로 소급하지 않는다.
- 모델별 유효 컨텍스트 한도로 원시 사용량을 정규화한다.
- `1 컨텍스트 상당량 = 2,000 XP`는 현재 밸런싱 상수다.
- 소수 XP 잔여는 제공사별로 저장해 다음 이벤트에 이월한다.
- 모델 또는 컨텍스트 한도를 판단할 수 없는 사용량은 `unclassified`로 보류한다.
- 과거 확정 XP는 모델 설정이 바뀌어도 재계산하지 않는다.
- UI에는 토큰 수가 아니라 XP·레벨·다음 레벨까지 남은 XP를 표시한다.

세부 출처·게임 정책·미완료 항목은 [PRODUCT_POLICY_BACKLOG](../PRODUCT_POLICY_BACKLOG.md)를 따른다. 온라인 동기화는 이 규칙을 서버에서 재검증하지만, 원시 로그를 받지 않는다.

## Desktop 동행 XP

[동행 성장 정책](../specs/2026-11-06-desktop-companion-growth.md)에 따라 Claude Desktop·ChatGPT 앱의 활성/유휴 신호로 별도 XP를 지급한다. 기본 60초당 1 XP, 계정당 UTC 하루 60 XP이며 토큰 성장 비용 공식을 적용하지 않는다. 기존 잔여 토큰·레벨·진화·기술 학습을 보존한다. 온라인 연속 heartbeat로만 인정하며 초기/단절/기기 변경은 기준점을 다시 잡는다. 전투 중에는 수집하지 않는다. 인정된 동행 활동 시간은 [잦은 야생 조우 정책](../specs/2026-11-06-frequent-wild-encounters.md)에 따라 조우 게이지도 올린다.

CLI 양수 활동이 관측되면 동행 부분 시간을 버리고 120초 억제한다. 지연 로그의 과거 실제 작업 시간과 완전한 대응은 불가능하다. 로컬 신호를 조작 불가능한 증명으로 취급하지 않는다. 서버 설정 `pokeailday.desktop-activity.seconds-per-xp`, `daily-xp-limit`, `cli-cooldown-seconds`로 밸런스를 변경하며 기존 확정 XP는 재계산하지 않는다.
