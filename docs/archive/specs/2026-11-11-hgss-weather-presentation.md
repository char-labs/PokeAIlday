> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/hgss-moves.md](../../domain/hgss-moves.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Feature Spec: HGSS 날씨 턴 연출과 대사

> Status: Verified
> Owner: char-yb
> Last verified against code: 2026-11-11
> Related plan: [실행 체크리스트](../../plans/2026-11-11-hgss-weather-presentation.md)

## Intent

[HGSS 날씨 규칙](2026-11-05-hgss-weather.md)은 구현돼 있다. 하지만 실제 싱글플레이(로컬) 화면은 원작과 다르다. 날씨 시작 대사가 4종 공통이고, 턴 끝 지속 대사와 날씨 애니메이션, 종료 대사가 없다. 날씨 피해는 깜빡임이나 HP 감소 연출 없이 바로 반영되며, 원작에 없는 상시 날씨 오버레이가 전장을 덮는다. 원작 battle script 순서를 기준으로 화면과 대사를 맞춘다. 2026-11-11 사용자 승인.

## Scope

### In scope
- 로컬 싱글플레이(야생·관장) 전투의 날씨 시작/지속/피해/종료 페이지와 연출.
- 원작 공통 배틀 애니메이션 18–22번 중 날씨 4종(19 비, 20 싸라기눈, 21 모래바람, 22 쾌청) 추출 및 재생.
- 원작 순서에 맞춘 로컬 턴 종료 처리. 필드 날씨를 개체별 잔여 효과(독·화상·씨뿌리기 등)보다 먼저 처리하고, 만료 턴에는 피해 없이 종료한다.
- 상시 날씨 오버레이 제거.

### Out of scope
- 서버 판정 전투(온라인 야생, 캐주얼 PvP)의 대사와 연출. 현재 서버 이벤트 문구는 그대로 두고 후속 작업으로 남긴다.
- 날씨 특성(잔비·모래날림 등), 지닌 도구 연장, 안개(18번) 날씨, 웨더볼.
- 효과음 재생. 앱에는 피해 깜빡임 효과음 경로가 없다.

## Behavior and acceptance criteria

- 날씨 기술 시전 성공 페이지는 기존 기술 고유 애니메이션 뒤에 날씨별 시작 대사를 보여 준다: `비가 내리기 시작했다!` / `햇살이 강해졌다!` / `모래바람이 불기 시작했다!` / `싸라기눈이 내리기 시작했다!`. 같은 날씨 재사용 실패는 기존과 같다.
- 턴 끝에 날씨가 남아 있으면 남은 턴을 하나 줄인다. 0이 되면 피해·회복 없이 종료 대사를 보여 주고 날씨를 지운다: `비가 그쳤다!` / `햇살이 약해졌다!` / `모래바람이 가라앉았다!` / `싸라기눈이 그쳤다!`.
- 0이 아니면 지속 대사 페이지(`비가 계속 내리고 있다!` / `햇살이 강하다!` / `모래바람이 불고 있다!` / `싸라기눈이 내리고 있다!`)를 띄운다. 대사가 뜨고 30 VBlank(15틱) 뒤 해당 원작 공통 애니메이션을 플레이어 쪽 개체를 행위자 겸 대상으로 재생한다. 날씨부정이 있어도 지속 대사와 애니메이션은 나오고 피해·회복만 막는다.
- 모래바람·싸라기눈 피해는 스피드 순서(랭크·마비·순풍·쓱쓱/엽록소 반영, 동속이면 플레이어 먼저)로 개체별 페이지를 만든다. 대사는 `모래바람이 {이름}을/를 덮쳤다!`이다. 대사 뒤 15틱 대기, 깜빡임 17틱, HP 감소 18틱 순으로 재생한다. 기절은 기존 기절 흐름을 따른다.
- 건조피부 쾌청 피해는 같은 깜빡임과 HP 감소를 쓴다. 비 회복은 깜빡임 없이 HP가 증가한다.
- 날씨 잔여 처리는 기존 특성 턴 종료(촉촉바디 등)와 독·화상·씨뿌리기·조이기 잔여 효과보다 먼저 일어난다. 만료 턴에는 촉촉바디가 발동하지 않는다.
- 전장에 상시 날씨 입자나 색조를 그리지 않는다. 현재 날씨는 접근성 레이블에만 남는다.
- 모션 감소에서는 애니메이션과 깜빡임 없이 대사와 최종 HP를 보여 준다.

## Policies and constraints

- Product/privacy policy: 토큰·로그 수집 변화 없음.
- Data/API compatibility: 세이브 형식(`BattleWeatherState`) 변경 없음. 서버 API/계약 변경 없음.
- Accessibility/platform constraints: Reduce Motion에서 입자·점멸 없음.

## Evidence and decisions

| Statement | Kind | Evidence or approver |
| --- | --- | --- |
| 턴 끝 날씨는 `--weatherTurns == 0`이면 종료 subscript, 아니면 `WeatherContinue`를 실행하며 애니메이션 ID는 비 19, 모래바람 21, 쾌청 22, 싸라기눈 20 | current fact (원작) | [battle_controller_player.c L1007-1100](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/battle/battle_controller_player.c#L1007-L1100) |
| `WeatherContinue`: 준비된 대사 → `PlayBattleAnimationFromVar` PLAYER → 스피드 순서 개체별 `EndOfTurnWeatherEffect` → 피해 대사 → `WaitButtonABTime 30` → `UpdateHp`(FlickerMon) | current fact (원작) | `subscript_0104_WeatherContinue.s`, `subscript_0002_UpdateHp.s` (pinned e1d5a46) |
| 종료 subscript(234–237)는 대사 + 30 대기만 있고 애니메이션이 없다 | current fact (원작) | `subscript_0234`–`0237` |
| `PlayBattleAnimationFromVar`는 `EmitPlayStatusEffect`로 행위자=대상 | current fact (원작) | `battle_command.c` `BtlCmd_PlayBattleAnimationFromVar` |
| UFC(필드·날씨) 처리가 UMC(개체별 잔여)보다 먼저 | current fact (원작) | `battle_controller_player.c` 턴 종료 상태 순서 |
| 영어 원문 msg_0197 800–812, 285 | current fact (원작) | `files/msgdata/msg/msg_0197.json` |
| 한국어 대사는 한국판 ROM 원문과 대조하지 않았다. 지속 대사는 기존 서버 문구를 재사용한다 | decision | 2026-11-11 사용자 승인 범위 |
| 로컬 엔진이 만료 턴에도 피해를 줘 총 5회 피해 | current fact (버그) | `LocalMoveEffects.weatherResidual` 기존 구현 |
| 동속 스피드 순서를 난수 없이 플레이어 먼저로 정한다 | decision | 로컬 RNG 스트림을 바꾸지 않기 위함 |

## Documentation and wiki impact

- Canonical docs to update: `docs/domain/hgss-moves.md`(날씨 표시/대사), `docs/domain/local-single-player.md`(턴 종료 순서·날씨 연출), `apps/macos/Projects/App/Resources/ASSET_SOURCES.md`(공통 애니메이션 추출 범위).
- 기존 [날씨 스펙](2026-11-05-hgss-weather.md)의 "기존 도트 전장 안에 날씨를 표현" 문장은 이 스펙으로 대체됐다고 표시한다.

## Verification

- PetDomain: 지속/종료/피해 페이지, 만료 턴 무피해(4회 피해), 날씨→독 순서, 스피드 순서, 날씨부정, 시작 대사 테스트.
- PetPresentation: 공통 애니메이션 19–22 로드·재생 길이, 지속/피해 타임라인 프레임(대기·깜빡임·HP), 모션 감소, 오버레이 제거 후 기존 서버 타임라인 테스트.
- `make macos-test`, 앱 빌드, `git diff --check`, 문서 링크 검사.

## Change record

- 2026-11-11: 초안 및 사용자 승인.
- 2026-11-11: 구현 및 검증. PetDomain 323, PetPresentation 481, GameSyncClientTests 45, DesktopPetWindow 2, TokenUsageTracking 15, AppUpdates 8, GameNotifications 8 테스트 통과(별도 DerivedData, `make macos-test`와 같은 스킴). `PokeAIlday` 앱 빌드, `make layout-check`, 문서 링크, `git diff --check` 통과. 4종 날씨 애니메이션 중간 프레임을 `build/ux-review/weather/`에 offscreen 렌더해 원작 파티클·배경 변화를 직접 확인했다. 실제 앱 실행, 실기 캡처와의 프레임 단위 대조, 한국판 ROM 문구 대조는 하지 않았다. 턴 시작 시 계산한 스피드로 날씨 피해 순서를 정한다(턴 중 랭크 변화는 반영하지 않음).
