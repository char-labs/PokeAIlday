> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 잦은 야생 조우 구현 계획

[승인 설계](../specs/2026-11-06-frequent-wild-encounters.md)

- [x] wild v6와 서버 조우 정책/분수 진행 상태 추가. CLI 고정 75 제거, 서버 출현 쿨다운을 무료 휴식과 분리.
- [x] Desktop 인정 초·epoch 연동 및 Swift 저장/계약 호환. 중복/blocked 진행 제거.
- [x] 임계값·혼합·쿨다운·재전송 테스트, 기존 테스트 기대값 갱신, 현재 정책 문서 갱신 및 검사.

## 결과

V18 wild v6, 공통 정수/분수 조우 정책과 Desktop epoch 연동, 별도 3분 출현 쿨다운 구현 완료. 기존 무료 휴식 20분 및 성장/배틀 보상 유지. CLI의 고정 75 credit 분기는 카탈로그 기반 판정으로 교체했다. 전체 API 199개, 최종 보정 후 통합 7개, macOS 62개/build 및 lint/contract/layout 통과. 현재 checkout의 다른 작업은 보존했고 빌드 결과는 충돌 방지를 위해 /tmp의 별도 경로를 사용했다. 상세 근거는 스펙의 검증 결과를 따른다.
