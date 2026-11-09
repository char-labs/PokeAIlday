# 통합 변경 검증과 전달 — 2026-11-09

사용자가 다른 세션의 변경까지 검토해 기능별 커밋과 푸시를 요청했다. 기존 작업 기록의 “커밋/푸시하지 않음”은 각 작업 당시의 경계이며, 이번 전달 요청이 그 이후 Git 전달을 승인한다. 설치·배포는 포함하지 않는다.

## 변경 묶음

- 클라이언트 싱글플레이와 서버 계정·PvP·교환·세이브 책임 명세. 동기화 A/B와 상세 서버 프로토콜은 제안 상태를 유지한다.
- 초기 제품 가치·재방문 지표 명세. 계측 SDK와 외부 전송은 추가하지 않는다.
- 최초 관장 승리 상금과 한국어 영상에서 확인한 지급 어휘. 일반 지급 분기 전체 문자열·이름/줄바꿈 차이는 [상금 QA](2026-11-09-hgss-gym-prize-money.md)에 남긴다.
- 원본 자료를 사용하는 종별 출현 자세·모션과 완료 시점.
- 다단히트의 개별 타격 계산·불변 재생 기록과 입력 잠금.
- 건강한 필수 교체의 안내 문구와 기존 전멸/회복·교체 흐름 검증 기록.
- 원작 엔진 비교 도구, 배경·팔레트·입자·대기·재생 속도의 입증된 보정. 전체 픽셀 일치와 정확한 SE/울음 대기는 [프레임 QA](2026-11-09-hgss-frame-parity.md)의 미완료 항목을 유지한다.

공유 파일은 인덱스에서 기능별 변경만 나눠 담았고 실제 작업 파일을 되돌리거나 정리하지 않았다. 웹의 자동 생성 `next-env.d.ts`는 정상 production 빌드로 기존 경로가 재생성되어 최종 소스 변경에서 제외됐다. ROM·영상·에뮬레이터 바이너리·개인 저장본·ignored QA 산출물은 커밋하지 않는다.

## 현재 통합 상태의 검증

| 실행 | 결과 | 로컬 기록 |
| --- | --- | --- |
| `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer make macos-test` | 7개 스킴 전체 성공, 773 tests | `/tmp/pokeailday-prepush-macos.log` |
| GameSyncClientTests / DesktopPetWindow / PetDomain / TokenUsageTracking | 23 / 2 / 284 / 15 tests 통과 | 같은 로그 |
| PetPresentation / AppUpdates / GameNotifications | 436 / 8 / 5 tests 통과 | 같은 로그 |
| 전체467 기술 양측·스크립트 분기 렌더링 | 438.068초, 통과. 원작 픽셀 동일성 검사는 아님 | 같은 로그와 `/tmp/hgss-all-move-renderer-smoke` |
| 최종 `PokeAIlday` Debug 앱 빌드 | 성공, 별도 derived data 사용 | `/tmp/pokeailday-prepush-app.log` |
| `make web-build` | 성공 | `/tmp/pokeailday-prepush-web.log` |
| 출현 exporter 테스트 | 7 tests 통과 | `/tmp/pokeailday-prepush-entry.log` |
| 배경 relocation / 첫16색 palette / 프레임 comparator 자체 검사 | 모두 통과 | 해당 스크립트 `--self-test` |
| 변경 Python 문법 검사 | 통과 | `py_compile` |
| 원작 capture frontend | `-O2 -Wall -Wextra -Werror` 컴파일과 `--selftest` 통과 | `/tmp/pokeailday-prepush-reference-frontend`, ignored `build/qa-prepush/` |
| 문서 상대 링크 / layout / staged whitespace·hook | 통과 | `make layout-check`, `git diff --cached --check`, `.githooks/pre-commit` |

API/Kotlin/DB/계약 구현은 변경하지 않아 API 테스트·lint와 DB 통합 검사는 재실행하지 않았다. 원작 전체 재캡처나 새 native UI 녹화를 수행한 전달 검증도 아니다. 이전 작업별 근거와 이번 전체 빌드/회귀 검사 범위를 구분한다. 사용자 설치본·실제 세이브를 교체하지 않고 DMG 배포·서명/공증도 수행하지 않는다.
