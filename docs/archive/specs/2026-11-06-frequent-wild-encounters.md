> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 잦은 야생 조우와 Desktop 연동

> 현재 macOS 앱의 춤과 전면 앱 기반 보상은 [2026-11-11 작업 반응 정책](2026-11-11-confirmed-agent-activity.md)을 따른다. 아래 내용은 이전 정책이며, 서버 호환 동작과 기존 저장값은 보존한다.

Status: Verified
Last verified against code: 2026-11-06

사용자 승인: CLI 2,500 유효 토큰, Desktop 인정 활동 3분, 조우 종료 후 최소 3분 간격, 두 활동의 진행률 합산과 기존 중복 억제, 한 번에 조우 하나만 유지.

- 새 불변 wild v6: encounterXP 25 credit, desktopEncounterSeconds 180, encounterCooldownSeconds 180. 1 CLI credit=100 유효 토큰. 기존 무료 휴식 cooldownSeconds 1200은 별도 보존.
- Desktop과 CLI는 같은 서버 게이지를 사용한다. Desktop 초는 정수 분수 잔여와 함께 누적해 배치 크기로 손실/추가 진행이 생기지 않는다. 카탈로그 버전 변경 시 정수 진행은 새 상한으로 clamp하고 분수 잔여는 리셋한다.
- cooldown 중에도 진행은 한 번의 출현 분량까지만 보존한다. 시간이 끝나고 유효한 새 활동이 들어오면 출현한다. 비활동 타이머로 자동 알림을 만들지 않는다.
- Desktop XP 일일 상한 이후에도 인정된 온라인 활동은 조우에 반영한다. XP 지급 상한·배틀 보상은 변경하지 않는다. CLI 감지 후 기존 120초 중복 억제를 공유한다.
- pendingEncounter/battle/pendingCapturedPokemon 상태에서는 진행과 잔여를 쌓지 않는다. 과잉 credit를 다음 조우로 이월하지 않는다. 같은 트랜잭션의 명령 receipt 및 계정 잠금으로 재전송/기기 경합을 처리한다.
- Desktop heartbeat에 선택적 epochId를 추가한다. 누락/이전 epoch는 성장에만 적용하고 조우에는 적용하지 않는다. 클라이언트는 epoch 변경 시 관측 기준점을 초기화한다.
- 기존 포켓몬·조우·배지 출현 풀·상점·포획 확률은 보존한다. 원시 로그/본문 전송, 앱 실행, 커밋/푸시 없음.

검증: CLI 25credit 임계값, Desktop 180초, 혼합 진행/분수/일일 XP 상한, cooldown/blocked/stale epoch/재전송, 기존 활동 성장 및 계약·macOS 모델 호환을 확인한다.

## 검증 결과

- 전체 API 199개 통과(실패/스킵 0). 마지막 구버전 게이지 clamp 보정 뒤 DesktopActivityIntegrationTest 7개 재검증 통과.
- 실제 PostgreSQL에서 Desktop 180초 출현, XP 일일 상한 이후 조우 진행, 혼합 10 CLI credit + 108 Desktop 초, 재전송 및 단일 pending 조우 보존 검증.
- 순수 정책에서 179/180초 경계, 179/180초 cooldown, stale epoch, blocked 진행 제거, 카탈로그 전환 잔여 초기화 검증.
- macOS PetDomain 62개 및 서명 없는 PokeAIlday build 통과. 분수/정책 버전 인코딩 누락을 테스트로 발견하고 수정했다.
- API lint·OpenAPI 계약·저장소 구조·문서 링크·git diff 검사 통과. 실제 앱 실행·운영 배포·커밋·푸시는 수행하지 않았다.
- 현재 문서: pokemon-catalog, progression, battle/hgss-probability-policy, server-and-sync, macos-controls 및 관련 선행 스펙의 대체 안내 갱신.
