> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/hgss-moves.md](../../domain/hgss-moves.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS 날씨와 턴 종료 효과

Status: Verified — 2026-11-05. Docker 회복 후 WeatherBattleIntegrationTest 5개 및 전체 API 127개(실패/오류/건너뜀 0), macOS 127개와 make check 검증 완료. 실제 앱은 직접 실행하지 않았다.

Related plan: [실행 체크리스트](../plans/2026-11-05-hgss-weather.md)

## 목적과 범위

실제 야생전의 공유 전장 상태로 쾌청·비·모래바람·싸라기눈을 구현한다. 기존 스냅샷·명령 receipt 트랜잭션을 사용하고 별도 테이블/컬럼은 추가하지 않는다. 원본 ROM 효과 리소스 대신 기존 도트 전장 안에 날씨를 표현하며 새 관리 패널은 만들지 않는다. (로컬 화면 연출은 [날씨 턴 연출 명세](2026-11-11-hgss-weather-presentation.md)로 대체됨: 원작 공통 애니메이션 사용, 상시 오버레이 제거.)

## 수락 기준

- 쾌청·비에는 잔여 피해가 없다. 쾌청은 불꽃 1.5배/물 0.5배, 비는 반대로 적용한다.
- 싸라기눈은 얼음 타입 외, 모래바람은 바위·땅·강철 타입 외의 살아 있는 개체에 최대 HP의 1/16을 버림해 최소 1 피해를 준다. 복합 타입 중 하나만 면역 타입이어도 면역이다. 4세대 순서로 날씨를 독·화상보다 먼저 처리한다. 사용 턴 포함 5턴 중 앞선 4회 잔여 피해 후 다섯 번째 턴 끝에 피해 없이 해제한다.
- 기술 날씨는 사용 턴을 포함해 5턴 지속한다. 같은 날씨 재사용은 실패하며 PP/턴은 소비한다. 다른 날씨는 교체하고 기간을 다시 시작한다. 종료 시 효과·연출을 제거한다.
- 구현된 관련 기술의 날씨 보정(번개·눈보라 명중, 날씨 회복 기술, 모래바람의 바위 특수방어)을 적용한다. 미구현 충전·교대·특성·지닌 도구 효과를 일반 피해로 위장하지 않는다. 날씨 특성/지닌 돌의 기간 연장·면역은 이 작업 범위 밖이다.
- 날씨는 서버 전장 스냅샷의 선택 필드로 저장한다. 이전 세이브는 맑은 기본 상태로 읽는다. 고정된 이전 ruleset을 변경하지 않고 새 버전을 활성화한다.
- 공격·아이템/포획 실패의 실제 진행 턴에서만 잔여 효과를 실행한다. 조회/폴링/명령 재시도는 날씨 턴이나 HP를 추가 소비하지 않는다. 배틀 종료 뒤 날씨가 다음 조우로 넘어가지 않는다.
- 서버 이벤트의 HP를 재생하고 클라이언트는 피해를 추측하지 않는다. 진입·폴링은 현재 날씨만 복원하며 이전 타격을 재생하지 않는다. Reduce Motion에서는 입자/점멸 없이 정적 날씨·대사와 HP 결과를 유지한다.
- 한국어 기술명과 대사, 기존 DS 상·하단 화면 및 조작을 유지한다. 펫 앱은 실행하지 않고 테스트와 offscreen 출력으로 확인한다.

## 근거와 문서 영향

원작 확인 자료: [pret HGSS 날씨 턴 갱신](https://github.com/pret/pokeheartgold/blob/master/src/battle/battle_controller_player.c#L1007-L1103), [Showdown Gen4 조건](https://github.com/smogon/pokemon-showdown/blob/master/data/mods/gen4/conditions.ts), [4세대 날씨 해설](https://www.smogon.com/dp/articles/battle_conditions). 현대 세대의 눈 방어 보정은 적용하지 않는다.

현재 엔진에는 날씨 상태가 없고 카탈로그는 관련 기술을 미지원으로 표시한다. `docs/domain/hgss-moves.md`, 배틀 UI 스펙, 서버 동기화 설명 및 OpenAPI를 구현과 함께 갱신한다. 기존 기술의 범용 애니메이션을 원작 모든 기술의 완전 재현이라고 주장하지 않는다.

## 검증

순수 엔진의 피해/면역/기간/교체/명중/회복 테스트, 저장 복사·구버전 호환 및 턴 통합 테스트, Swift 상태·이벤트 디코딩/타임라인/모션 감소/offscreen 연출 테스트. `make api-lint`, `make api-test`, `make macos-test`, 앱 빌드, contract/layout/diff 검사 결과를 완료 시 기록한다.

기간 근거: 원작 `UFC_STATE_SANDSTORM`/`UFC_STATE_HAIL`은 `--weatherTurns == 0`이면 종료 스크립트, 그렇지 않으면 지속 스크립트를 실행한다. 시뮬레이터와도 대조해 만료 턴의 잔여 피해 누락을 의도된 규칙으로 고정했다.

## 실행 증거 (2026-11-05)

- `make api-test`: 초기 날씨 연결 상태에서 전체 117개 통과. 이후 학습 체크포인트 호환 갱신 및 추가 테스트를 반영했으므로 이 결과를 최종 전체 회귀 통과로 확대하지 않는다.
- `./services/api/gradlew -p services/api test --tests '*HgssWeatherTest' --tests '*WeatherTurnServiceTest' --tests '*GameSnapshotCodecTest'`: 최종 19개 통과 (엔진 9, 실제 카탈로그/턴 서비스 3, 직렬화 7). 화상→날씨→정수 보정, 기간/면역/최소 피해, 실제 시전 PP, 저장 후 턴 재구성, 만료 턴 피해 없음, 아이템 반격 턴, 잘못된 슬롯 거부를 확인했다.
- `make api-lint`, `make contract-lint layout-check`, `git diff --check` 통과. 관련 문서의 상대 링크 검사 통과.
- macOS: Domain 52, TokenUsageTracking 11, Presentation 50, AppUpdates 8, GameNotifications 3 테스트 통과 기록을 확인했다. `make macos-test` 실행 중 다른 세션 편집의 일시적 컴파일 실패가 있었으며, 이후 Presentation/GameNotifications를 개별 재실행해 통과했다. `PokeAIlday` 앱 빌드 통과. 펫 앱은 실행하지 않았다.
- 네 가지 날씨와 모션 감소의 offscreen PNG 8개를 생성했다. 비/싸라기눈 이미지를 검사해 입자가 전장 안에 있고 HUD/명령을 가리지 않음을 확인했다. ROM 원본 날씨 스크립트의 프레임 단위 복제를 주장하지 않는다.
- 추가 `WeatherBattleIntegrationTest` 5개를 작성했으나 재실행 시 Testcontainers가 Docker ping 응답에서 대기했다. OrbStack 소켓 `/_ping`도 3초 내 응답이 없어 해당 테스트 실행을 중단했다. 동일 명령 8개 동시 요청/receipt 재사용/롤백/회복약 턴/기존 v1 학습 전환의 DB 통합 검증은 **미완료**다. Docker가 복구되면 이 클래스와 최종 전체 API 테스트를 실행해야 한다. 다른 서비스에 영향을 주는 Docker 재시작은 수행하지 않았다.

후속 검증: 아래 Docker 장애 기록은 초기 검증 당시의 기록이다. 2026-11-05 복구 후 DB 통합 5개 및 전체 API 검증을 완료했다.
