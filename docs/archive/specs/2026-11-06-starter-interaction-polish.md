> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 첫 포켓몬 선택 입력·등장 연출

Status: Verified (자동 테스트·offscreen 범위) — 사용자의 후속 작업 진행 요청(2026-11-06)에 따라 P2 입력/시각 개선을 진행한다.

## 범위와 수용 기준

- 확인 진입 후 기존 0.5초 중복 입력 방지를 유지하며 버튼에 `잠시만요`와 비활성 상태를 표시한다. 취소는 즉시 가능하다.
- 포인터가 볼 영역에 진입할 때 해당 후보를 선택한다. 정지한 포인터는 이후 키보드 선택을 덮어쓰지 않는다.
- 같은 PetView 생명주기에서 팝오버를 닫았다 열어도 마지막 후보를 유지한다. 확인 단계는 초기화하며 게임 저장/서버 데이터에 후보를 저장하지 않는다. 파티 생성·복원 시 후보를 폐기한다.
- 가방 화면과 포켓몬 미리보기에 짧은 단계식 등장 연출을 제공한다. 움직임 감소 시 즉시 전체 표시한다. 닫기/취소에 지연된 게임 변경은 없다.
- 기존 512×384 화면, 단일 최종 확정, 실패 메시지 및 키보드 확인 포커스를 유지한다.

## 경계

새 효과음·울음소리·설정은 추가하지 않고 무음을 유지한다. 원작 모델·프레임·오디오를 확보한 것으로 주장하지 않는다. 이번 연출은 기존 작성 도트 그림의 화면 전환이며 원작 3D 가방 뚜껑 애니메이션 복제는 아니다.

## 검증 / 문서

순수 상태 경계, 후보 재진입, 모션 감소, offscreen 이미지, Presentation 테스트와 unsigned 앱 빌드를 확인한다. 앱 직접 실행과 실제 VoiceOver 검증은 하지 않는다. [계획](../plans/2026-11-06-starter-interaction-polish.md), 조작 가이드와 P2 후속 목록을 함께 갱신한다.

## 실행 결과 (2026-11-06)

- PetPresentation 80개 테스트 통과 (`/tmp/starter-polish-tests-final.log`). 0.5초 경계·단일 확정·후보 재진입·유한 단계/움직임 감소 테스트 포함.
- PokeAIlday unsigned 빌드 통과 (`/tmp/starter-polish-build.log`).
- offscreen 대기 버튼 및 전체 가방 이미지를 확인했다. 512×384 크기 검증 포함.
- `make layout-check`, `git diff --check`와 변경 문서의 상대 링크 검사 통과.
- 호버는 진입 이벤트에서만 변경하고 재진입 후보는 PetView에서 소유하는 경로를 코드 검토했다. 실제 포인터/키 반복/VoiceOver/팝오버 동작은 앱 직접 실행 제한으로 검증하지 않았다.
- 게임 규칙·서버·저장 형식·음향은 변경하지 않았다. 원작 뚜껑/획득 연출 및 울음소리는 후속 범위다.
