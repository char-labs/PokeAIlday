> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# v0.1.0 로컬 싱글플레이 전환

> 2026-11-09 후속 승인: 계정 연결 이후에도 싱글플레이 규칙은 로컬에 유지한다. 서버는 계정·PvP·교환·세이브/동기화를 담당한다. [책임 명세](../../specs/2026-11-09-client-server-responsibilities.md)가 온라인 재도입의 목표 경계를 정한다. 현재 로컬 전용 검증 기록과 온라인 비활성은 유지하며, [상세 설계](../../specs/2026-11-09-online-services-design.md)의 A/B 동기화는 미결정이다.

Status: Verified — 2026-11-06 옵션 1 및 아래 명시된 로컬 v1 지원 범위
Last verified against code: 2026-11-06 (working tree)

근거: Obsidian `projects/PokeAIlday/서버 없는 로컬 싱글플레이 가능 범위와 전환 방향`.
Java/API/DB 없이 활동→성장→조우→전투·포획→상점·회복→관장전·배지를 실행한다.
기존 서버 코드·저장본은 보존하며 로컬 기록을 온라인으로 자동 업로드하지 않는다.

## 승인된 경계

로컬 전용 UI, 별도 신규 프로필 1개를 사용한다. GitHub·온라인 PvP·다기기 동기화 UI는
주석으로 비활성화 이유를 기록하고 실행 분기로 숨긴다. 기존 코드·저장본·전송 대기열을 보존한다.
온라인 저장 자동 복사·업로드는 하지 않는다. 야생 배틀·관장전은 로컬에서 유지한다.
공개 배포·Developer ID 서명·공증은 이번 구현 요청과 분리한다.

## 구현 순서와 완료 기준

1. 독립된 버전 1 로컬 저장 파일, 원자적 쓰기, 직전 정상본 백업, 손상 시 복구.
2. 확정한 모드의 명령 경로·계정 UI와 활동 수집 연결. 게임 실행 중 API 요청 0건.
3. 번들 카탈로그와 시드 난수로 스탯·상성·특성·명중·포획 정책 및 관장전 구현.
4. 구매·회복·PP·파티 제한·학습·진화·배지 보상 원자적 반영.
5. 백업 내보내기/복원 UI, 서버 중지 상태 E2E, v0.1.0 빌드 검증.

기존 레거시 `TrainerGame.useMove`는 보존하며 현재 앱의 로컬 명령은 `performLocalCommand`와 `LocalCombat`을 사용한다. 서버 엔진과 완전 동등하지 않다.
`applyGymBattleResult`만 호출하여 관장전 구현이 완료됐다고 판단하지 않는다.
CLI 원본 로그·대화는 외부 전송하지 않고 Desktop 관찰을 실제 토큰으로 표시하지 않는다.

저장 계층은 서버 권위/공유 활동 저장본과 미지원 스키마를 거부한다. 미지원 버전을
손상으로 간주해 이전 백업으로 자동 되돌리지 않는다. 쓰기 실패 시 호출자는 이전 게임을 유지한다.
명령을 복사본에 적용→저장 성공→UI 발행 순으로 연결해야 한다.

미지원 특수 기술/날씨의 전체 서버 동등성은 이번 로컬 v1 완료 주장에 포함하지 않는다. 미지원 기술은 사용 불가로 표시한다.

구현 체크리스트: [로컬 전환 계획](../plans/2026-11-06-local-single-player-v010.md).

## 추가 승인: 배틀 UI (2026-11-06)

- 기술 카드의 타입과 PP는 선택 테두리 안쪽에 고정 여백을 확보한다.
- 한 턴을 한 문자열로 표시하지 않는다. 기술 사용, 상성 문구, 상대 기술을 별도 대화 페이지로 전달한다.
- 클릭 또는 Enter로 다음 페이지를 읽고, 모두 읽기 전에는 공격/도구 명령을 추가로 받지 않는다.
- 대화 페이지는 해당 행동 직후의 HP/PP 스냅샷을 표시한다. 읽기를 마치면 행동 선택으로 돌아간다.
- 배틀 패널은 기존 큰 화면 532×816pt의 절반인 266×408pt로 표시한다. 다른 화면은 유지한다.

로컬 전투 지원/미지원 handler 경계는 [로컬 규칙](../../domain/local-single-player.md)에 명시한다.
Kotlin 전투 엔진 전체/모든 특수 기술과 동등하다는 뜻은 아니다.

## 검증 증거

- `make macos-test`: 7개 스킴, 198개 테스트 통과 (`/tmp/local-verification.log`).
- Release universal app build 성공 (`/tmp/local-app-final-build.log`), 로컬 ad-hoc 서명 검증.
- 별도 QA 번들/프로필에서 실제 앱 확인: 스타터 선택, 온라인 UI 숨김, 상처약 구매(3,000→2,700), 백업 내보내기/확인 후 복원, 재시작 상태 유지.
- API 8080 / DB 5432 리스너가 없는 환경에서 실제 활동 조우, 공격/PP 차감, 도주, 웅 관장전 2마리 파티 진입 확인. 앱 TCP 소켓 조회에서도 연결 없음. 모든 온라인 명령 진입점은 로컬 분기에서 차단.
- 266×408pt 배틀 패널, 기술 타입/PP 테두리 안쪽 배치, 몸통박치기→상성 결과→꼬마돌 웅크리기 대화 분리와 Enter/클릭 진행·행동 잠금 확인.
- 테스트는 별도 QA 프로필을 사용했다. 사용자 온라인 저장은 수정하지 않았다.
- API/Kotlin 파일 변경 없음. API/웹 검증 및 Developer ID 서명·공증·공개 업로드는 실행하지 않았다.
