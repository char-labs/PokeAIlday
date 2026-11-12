> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/kanto-gyms-and-encounters.md](../../domain/battle/kanto-gyms-and-encounters.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 관동 관장 HGSS 시각 연출

Status: Verified — 2026-11-06 사용자 승인 범위 구현·검증 완료. 앱 실행·배포 없음.

## 범위

기존 8관장/서버 배지 정책을 유지하고 HGSS 관장 원본 스프라이트를 앱에 번들한다. 독수는 HGSS 사천왕, 비주기는 HGSS 이벤트 모습이다. 다음 도전 화면에 관장 이미지를 표시하고 배틀 시작에 VS 컷인, 관장 등장, 볼 투척 및 포켓몬 등장 순서를 연결한다. 결과에는 같은 관장 이미지를 재사용한다. 별도 원본 승패/투척 프레임이 확인되지 않으면 원본 sprite와 앱 작성 이동/페이드 연출로 구분하며 원작 프레임 완전 복제를 주장하지 않는다.

## UX와 정합성

기존 DS 화면 규격과 명령 화면을 유지한다. 장식용 패널이나 추가 창을 만들지 않는다. 서버 응답으로 확정된 gymId만 사용하고 서버 판정/보상/스키마를 바꾸지 않는다. 관장 시작은 한 전투당 한 번, 다음 상대 교체는 포켓몬 등장만 재생한다. 이미 진행 중인 전투 복귀 시 명령을 막는 긴 재생을 반복하지 않는다. 모션 감소는 짧은 정적 전환을 사용한다. 실패/취소/종료 시 제어 잠금을 해제한다.

## 완료 기준

- 8관장 이미지 출처·버전·해시·치수 기록 및 오프라인 검사.
- 관장 도전 화면, VS, 투척, 결과가 실제 전투 흐름과 연결.
- 최초 시작과 상대 교체, 종료 및 모션 감소 테스트.
- 앱을 실행하지 않고 offscreen 시각 검사와 macOS 테스트/빌드 검증.
- 현재 문서와 출처 고지 갱신. 특별 보상은 후속으로 유지.

## 구현과 증거

- Smogon canonical HGSS 고정 revision `d98f9e5b35e23500bdffdd1237d5482bdee9be49`의 원본 8개 정적 PNG, 총 5,896바이트를 포함했다. 오프라인 검사 통과.
- `GymLeaderTimeline`/`HGSSGymLeaderOverlay`는 VS·등장·투척·결과를 기존 전장 안에 표시한다. 긴 연출은 성공한 로컬 startGym 응답의 상대 ID에만 연결하고 사용 후 소비한다. 상대 교체는 기존 포켓몬 등장만 재생한다. receipt gate와 취소 defer가 명령 제어를 복원한다. 전투 종료 승패는 최종 receipt와 서버 배지로 확인하며, 포기는 기존 서버 메시지로 즉시 종료한다.
- 원작의 별도 VS 얼굴 초상화, 관장 승패/투척 전용 원본 프레임이나 음원은 포함하지 않는다. 동일 원본 sprite와 앱 작성 연출로 구현했다.
- `make macos-test`: DesktopPetWindow 2, PetDomain 61, TokenUsageTracking 12, PetPresentation 67, AppUpdates 8, GameNotifications 5 통과. 로그 `/tmp/pokeailday-trainer-macos-final.log`.
- 전체 PokeAIlday 앱 빌드 통과. 로그 `/tmp/pokeailday-trainer-app-build.log`. 앱은 실행하지 않았다.
- offscreen 관장 8명, 도전 화면, VS·투척·승패·모션 감소 이미지를 검사했다. 생성물은 ignored `docs/generated/hgss-audit/`에 있다.
- API/DB 정책은 이번 시각 연출 변경에 포함하지 않아 서버 테스트는 재실행하지 않았다. 특별 보상은 기존 후속 문서 범위로 유지한다.

- 최종 실제 전장 + 하단 대기 명령 통합 렌더 검사 포함 PetPresentation 68개 통과 (`/tmp/pokeailday-trainer-integrated-test.log`). 최종 macOS 전체 구성 기준 156개 테스트 통과이며, API 테스트 결과를 합산하지 않는다.

- 전투 연출 중 하단 안내는 서버 대기와 구별해 “잠시 기다려 주세요”를 사용한다. 결과 마지막 종료 프레임을 노출하지 않아 종료 직전 포켓몬이 다시 표시되는 것을 방지한다.
