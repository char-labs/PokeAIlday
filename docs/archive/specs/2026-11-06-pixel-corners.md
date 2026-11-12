> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# macOS 게임 UI의 작은 도트 라운드

Status: Verified (자동 테스트·offscreen 범위) — 사용자가 제안한 공통 radius 적용안을 승인했다.

## 수용 기준

- 기존 DS 2배 좌표에서 버튼·선택 항목·정보 패널·대화창·아이템 슬롯은 4pt, 팝오버 외곽은 8pt, HP·경험치·진행 바는 2pt 토큰을 사용한다.
- 부드러운 곡선 대신 2pt 단위의 계단식 모서리를 공통 Shape로 구현한다. 배경·테두리·클리핑은 같은 모양을 사용한다.
- 스프라이트, 원본 파티 그림, 배틀 HUD의 비대칭 실루엣은 보존한다. 해당 그림 자체에 임의의 둥근 마스크를 씌우지 않는다.
- 레이아웃 크기·글꼴·색·입력/선택 상태·접근성 라벨·게임 규칙을 변경하지 않는다. 버튼의 기존 직사각형 클릭 영역을 유지한다.
- macOS 범위만 수정한다. 웹 리디자인은 별도 작업이다.

## 검증

기존 offscreen 화면 렌더와 Presentation 테스트, unsigned 앱 빌드, diff/문서 링크를 검사한다. 앱 직접 실행은 하지 않는다.

[구현 계획](../plans/2026-11-06-pixel-corners.md)

## 검증 결과 — 2026-11-06

- PetPresentation 80개 테스트 통과 (`/tmp/pixel-corners-tests-final.log`). 기존 파티 HP 색상·화면 치수·선택 화면·배틀·업데이트 렌더 검사를 포함한다.
- unsigned PokeAIlday 앱 빌드 통과 (`/tmp/pixel-corners-build.log`).
- offscreen 상점 외곽/슬롯, 스타팅 대기 버튼/대화창, 능력치 패널/탭을 시각 확인했다. 산출물은 Git 제외 `docs/generated/hgss-audit/`에 있다.
- `make layout-check`, `git diff --check`, 이 변경의 문서 상대 링크 검사 통과.
- 앱 직접 실행 및 실제 마우스·VoiceOver 사용성 검증은 수행하지 않았다.
- 현재 규칙은 [HGSS 디자인 시스템](../../design/hgss-interface.md)에 반영했다. 원본 파티 이미지와 비대칭 배틀 HUD를 제외한 공통 컴포넌트에 적용하며, 모든 픽셀 그래픽을 일괄 둥글게 만들지 않는다.
