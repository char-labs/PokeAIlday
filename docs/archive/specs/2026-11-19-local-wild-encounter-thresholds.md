# 로컬 야생 출현 기준 상향

Status: Verified (자동 테스트)
Approval: 2026-11-19 사용자 결정. Desktop 인정 활동 5분, 유효 토큰 40,000개.
Current contracts: [로컬 모험](../../domain/local-single-player.md), [조우 정책](../../domain/battle/hgss-probability-policy.md#활동-기반-조우-v6), [macOS 조작](../../guides/macos-controls.md)

- 특성 보정이 없고 빈 게이지에서는 유효 토큰 39,999개 또는 Desktop 인정 활동 299초까지 출현하지 않고, 40,000개 또는 300초에서 출현한다. 혼합 적립은 새 기준에 따라 같은 게이지를 채운다.
- 기존 저장의 적립 credit과 소수 진행을 보존한다. 조우 종료 후 최소 180초 간격, 특성 보정, 활동 중복 억제, 성장 XP, 서버 조우 정책을 유지한다.

## 검증

- PetDomain 412개와 GameSyncClientTests 61개 통과. 토큰과 Desktop 경계, 혼합 진행의 저장·복원, 종료 후 간격, 특성 보정과 Desktop 출현 알림을 검사했다.
- macOS 로컬 디버그 빌드 성공. 실제 Desktop 작업을 5분 동안 실행하는 수동 확인은 하지 않았다.
