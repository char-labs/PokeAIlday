> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 상점·보관함 확인창 UX

Status: Verified (코드·자동 테스트·offscreen 범위) — UX 점검 및 후속 개선 요청 범위에서 기존 동작을 보완한다.

## 점검 결과

- 상점/가방 확인창: 좌우 키가 소비되지만 취소·실행 버튼 포커스는 없고 Enter는 항상 실행을 시도한다.
- 배경 슬롯/페이지/포켓의 마우스 입력은 확인창 표시 중에도 활성이다.
- 빈 가방 Enter는 실행 대상이 없어 무반응이다. 마우스로만 상점 이동이 가능하다.
- 이미 닫은 안내도 새 항목의 설명 대신 표시될 수 있다(`notice ?? selected.explanation`).
- 첫 실행은 복원/로컬 생성 경로 및 중복 확정 방지, 파티는 상세/대표 변경, 배틀은 대기 중 행동 차단이 구현되어 있다. 실사용 품질을 검증한 것은 아니다.

## 수용 기준

1. 항목 확인창의 취소/실행에 좌우(상하도 지원) 커서를 제공한다. 기존 두 번 Enter 실행은 유지한다. 비활성 행동은 키보드로도 실행되지 않는다.
2. 확인창이 열리면 뒤의 마우스/접근성 항목과 페이지·포켓·메뉴 단축키가 선택을 바꾸지 못한다. 도움말은 허용한다. Esc/B는 확인창만 닫는다.
3. 빈 가방은 Enter로 상점 이동, 좌우로 돌아가기/상점 선택이 가능하다. 빈 상점처럼 보조 동작이 없으면 Enter는 돌아가기다. 빈 포켓은 Tab 및 포켓 클릭으로 다른 포켓 탐색을 유지한다.
4. 취소한 안내는 새 항목 설명을 덮어쓰지 않는다. 새 notice 값은 다시 표시한다.
5. 가격·해금·구매·회복 판정은 기존 서버 경로를 유지한다. UI는 성공을 추측하거나 명령을 자동 재시도하지 않는다.

## 범위 및 보류

512×384 도트 UI를 유지한다. 회복 화면의 작은 글자/대상 선택 키보드 흐름, 실제 OAuth/VoiceOver/팝오버 E2E, 원작 뚜껑/음향은 후속 검토 대상이다. 이번 작업에서 새 정책이나 음향을 추가하지 않는다.

[계획](../plans/2026-11-06-item-action-ux.md)

## 검증 결과

- PetPresentation 83개 테스트 통과 (`/tmp/item-ux-tests.log`). 추가 테스트: 확인/취소·비활성 실행 차단·배경 단축키 소비·빈 상태 출구, 확인창/비활성/빈 가방/빈 상점 렌더.
- PokeAIlday unsigned 빌드 통과 (`/tmp/item-ux-build.log`).
- offscreen 확인창·빈 가방·빈 상점 이미지에서 포커스, 안내, 버튼이 512×384 안에 표시됨을 확인했다.
- `make layout-check`, `git diff --check`, 변경 문서 상대 링크 검사 통과.
- 실제 마우스 차단/접근성 탐색은 코드로 확인했으며 앱 실행으로 검증하지 않았다. 네트워크 구매/회복 E2E는 이번 UI 변경 범위에서 실행하지 않았다.

## 후속 우선순위

1. 회복 대상/PP 기술 선택: 도트 글꼴 크기, 6마리 상태 가독성, 방향키 탐색 및 처리 중 피드백을 함께 개선.
2. 상품 목록을 받지 못한 상태와 실제 빈 목록 구분, 현재 화면 내 재조회 경로 검토. 서버 응답 상태를 먼저 확인하고 성공/실패를 추측하지 않는다.
3. 실행 허용 환경에서 첫 실행·복원·선택창·VoiceOver·네트워크 실패 E2E.
4. 원작 뚜껑/획득 연출과 음향은 기존 보류 유지.
