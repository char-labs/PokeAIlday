> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 스타팅 가방 선택 구현 계획

Spec: [스타팅 선택: D/P 가방 연출](../specs/2026-11-06-starter-briefcase.md)

Status: 구현·검증 완료. 앱 직접 실행 없음. 2026-11-06 사용자 요청에 따라 구현/문서 단위 커밋·푸시 진행.

후속 검토: [첫 포켓몬 선택 이후 UX](../../plans/2026-11-06-first-pokemon-ux-follow-up.md).

- [x] 관동 세 종 유지 및 탐색→확인→확정 UX 승인.
- [x] 원작 자료 조사와 재현 범위 기록. Platinum 역분석의 선택 로직과 모델 형식을 확인; D/P 원본 프레임 동일성은 미검증. 사용자 “1,2” 답변에 따라 조사와 코드 작성 도트 재구성을 병행.
- [x] 빈 파티의 의도적인 물음표 표시를 제거. 세 종의 앱 번들 리소스 해시 일치 확인, 메뉴 아이콘의 두 번들 경로 지원. 사용자가 실행했던 이전 빌드의 이미지 누락은 재현했다고 주장하지 않음.
- [x] 공유 선택 상태 모델의 이동·확인·취소·재시도·중복 확정 방지 테스트. 기존 키 반복 방지 라우터 사용.
- [x] DS 논리 좌표의 가방·볼·그림자와 선택 모션 구현.
- [x] 스프라이트 확인창과 단일 확정·취소 처리. 파티가 생기면 화면 조건으로 제거하며 확정 콜백도 빈 파티를 재검사.
- [x] offscreen 렌더, 접근성 레이블 코드 검토 및 움직임 감소 확인. 실제 VoiceOver/마우스/키보드 수동 실행은 하지 않음.
- [x] PetPresentation 72개 테스트, 문구 변경 후 시각 테스트 1개 재실행, 앱 빌드·layout-check·diff 검사 통과. 문서·출처 갱신.

## 검증 기록

- `/tmp/starter-tests-final.log`: 72개 테스트 통과.
- `/tmp/starter-copy-check.log`: “첫 포켓몬” 문구 반영 후 시각 테스트 통과.
- `/tmp/starter-copy-build.log`: unsigned 앱 빌드 통과.
- `docs/generated/hgss-audit/starter-*.png`: 선택 3종, 확인 3종, 누락 대체, 움직임 감소, 첫 진입 총 9개 렌더. Git 제외 경로.
- `make layout-check`, `git diff --check` 통과. 서버/API 변경이 없어 서버 테스트는 실행하지 않음.
