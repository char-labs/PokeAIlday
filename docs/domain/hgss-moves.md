# HGSS 기술·타입·능력치 정책

정책의 원본은 PokeAPI CSV 고정 revision `e5b79b2e15d7c50735a945936afd4cd1cfd94eae`의 HGSS(version group 10) 데이터다. 최신 세대의 위력·PP·명중률·타입을 그대로 쓰지 않고 변경 이력을 역적용한다. 생성기는 `scripts/import-hgss-battle-catalog.py`, 검토한 효과 처리 목록과 과거 랭크 보정은 `database/reference/hgss-battle-handlers.json`, 최초 게시본은 `V6__hgss_battle_catalog.sql`이다. 실행 중 외부 API를 조회하지 않는다.

## 데이터와 지원 범위

- 1세대 151종, 레벨업 목록 2,008개, 고유 레벨업 기술 370개 및 발버둥을 포함한다. TM·교배·가르침 기술은 이 목록에 추가하지 않는다.
- 총 371개 정의 중 229개는 현재 엔진에서 실행한다. 일반 피해, 주요 상태이상·혼란, 랭크 변화, 회복·흡수·반동, 연속 공격과 일부 고정 피해 등을 처리한다.
- 나머지 142개는 `supported: false`다. 타입·이름·학습 레벨은 보존하며, 배우기 화면에서 미지원 안내를 보이고 배틀 기술 버튼을 비활성화한다. 기타 필드·특성·지닌 도구·교체·지연 공격·반사·변신 등 별도 상태 모델이 필요한 기술을 단순 피해 기술로 위장하지 않는다.
- 기술의 `handler`와 데이터는 다음 불변 카탈로그 버전으로 확장한다. 아직 구현하지 않은 처리기를 지원 중으로 게시하면 검증에서 거부한다.
- [특성 9종의 부분 지원](battle/abilities.md)을 제외한 특성·지닌 도구의 전투 보정, 트레이너의 6마리 교대전, 카트리지 전체 특수 상호작용을 구현했다는 뜻은 아니다. 기존 시작 포켓몬 중 `serverStats`가 없는 레거시 개체는 기존 HP/능력치 호환 경로를 유지한다.

## 날씨 (hgss-battle-v2)

[V13](../../database/migrations/V13__hgss_weather_rules.sql)은 기존 v1을 보존하고 날씨 기술 네 가지를 지원하는 v2를 추가했다. v3는 특성을 추가했고, 현재 활성 버전은 v3 규칙에 기술 한국어 이름 40개만 바꾼 v4다([V20](../../database/migrations/V20__hgss_korean_move_names.sql), [명세](../specs/2026-11-23-hgss-korean-move-names.md)). 진행 중 배틀은 기존 버전을 유지한다. 배틀 밖의 v1 학습 체크포인트는 호환되는 v2로 올리며 소유/대기 기술의 PP·순서·학습 이력은 보존한다.

| 날씨     | 턴 중 보정                                          | 턴 끝 피해 면역       |
| -------- | --------------------------------------------------- | --------------------- |
| 쾌청     | 불꽃 1.5배, 물 0.5배, 번개 명중 50%, 신규 얼음 방지 | 모두 (잔여 피해 없음) |
| 비바라기 | 물 1.5배, 불꽃 0.5배, 번개 필중                     | 모두 (잔여 피해 없음) |
| 모래바람 | 바위 타입 특수방어 1.5배                            | 바위·땅·강철          |
| 싸라기눈 | 눈보라 필중 (현대 세대 눈의 방어 보정 없음)         | 얼음                  |

면역 외 대상은 `max(1, floor(최대 HP / 16))` 피해를 입는다. 복합 타입 중 한 타입만 면역이어도 피해가 없다. 날씨 회복 기술은 기본 1/2, 쾌청 2/3, 다른 날씨 1/4 회복한다. 실제 회복량은 정수 버림한다.

날씨는 사용 턴을 포함해 5턴 유효하며, 4세대 순서대로 다섯 번째 턴의 공격까지 보정한 뒤 턴 종료에서 해제한다. 따라서 잔여 피해는 앞선 4회에 적용한다. 같은 날씨 재사용은 PP/턴을 쓰지만 연장하지 않으며, 다른 날씨는 교체·기간 초기화한다. 날씨 피해는 독·화상보다 먼저, 랭크·마비 반영 스피드 순서(동속 난수)로 처리한다. 현재 단일 개체 야생전에서는 첫 기절로 전투를 종료한다.

남은 날씨는 기존 세이브 `battle.weather`에 저장하고 연출 영수증에는 명령 전 `initialWeather` 및 시작/유지/피해/종료 이벤트를 남긴다. 폴링·명령 재시도는 턴을 더 소비하지 않는다. 별도 날씨 테이블은 없다. 지원하는 건조피부 날씨 효과를 제외한 특성·지닌 도구·솔라빔 충전·웨더볼은 아직 구현 범위가 아니며 관련 미지원 기술을 활성화하지 않는다. [상세 스펙](../archive/specs/2026-11-05-hgss-weather.md).

로컬 싱글플레이 화면은 상시 날씨 오버레이 없이 원작처럼 턴 끝마다 지속 대사와 공통 날씨 애니메이션을 재생한다. 시작·피해·종료 대사도 날씨별로 표시한다. 서버 판정 전투의 이벤트 문구는 아직 이 대사로 바꾸지 않았다. [날씨 연출 명세](../archive/specs/2026-11-11-hgss-weather-presentation.md).

## 레벨업·학습

서버는 포켓몬별 카탈로그 버전·처리한 레벨·종·처리한 기술 ID·대기열을 저장한다. 빈 기술 칸이 있으면 습득하고, 4칸이 차면 순서대로 기존 기술 교체 또는 새 기술 포기를 선택한다. 여러 레벨이 한 번에 올라도 선택을 잃지 않는다. 대기열 첫 기술과 소유 포켓몬·선택 슬롯을 서버가 확인하며, 같은 명령 UUID 재시도는 한 번만 처리한다. 배틀 중에는 기술 교체를 할 수 없다.

야생 포켓몬은 출현 레벨까지 배울 수 있는 최신 4개 기술로 초기화한다. 기존 개체는 서버 명령 경계에서 한 번 카탈로그에 편입하며, 겹치는 기술의 PP는 해당 세대의 합법적 최대치 안에서 보존한다. 편입 시 레거시 기술 구성을 HGSS의 해당 레벨 구성으로 전환할 수 있다.

macOS는 레벨·진화 변경을 감지해 `refreshLearning` 명령을 요청한다. 로컬에서 임의의 40위력/20PP 기술을 추가하지 않는다. 선택은 `learnMove`에 포켓몬 ID, 대기 기술 ID, 교체 슬롯(포기 시 −1)을 전송한다. 서버 관리 개체의 기술·대기열·PP를 전체 세이브 PUT으로 조작할 수 없다. 기존 토큰/XP 성장 증빙 체계 자체를 교체하는 작업은 이 변경에 포함하지 않는다.

## 상성과 피해량

| 공격 / 대상              |   타입 보정 |
| ------------------------ | ----------: |
| 바위 → 리자몽(불꽃/비행) |         4배 |
| 물 → 뿔카노(땅/바위)     |         4배 |
| 전기 → 갸라도스(물/비행) |         4배 |
| 풀 → 리자몽(불꽃/비행)   |         ¼배 |
| 전기 → 뿔카노(땅/바위)   |        무효 |
| 고스트·악 → 강철         | ½배 (4세대) |

4세대이므로 페어리는 없으며 삐삐는 노말 타입이다. 물리 기술은 공격/방어, 특수 기술은 특수공격/특수방어를 사용한다. 자속 1.5배, 난수 85–100%, 급소, 화상과 정수 버림을 적용한다. 화상 보정은 기본 피해의 `+2` 이전, 급소·난수·자속·두 방어 타입 보정은 이후 순서다. 무효는 최소 1 피해로 바꾸지 않는다. 고정 피해 기술은 타입 무효 여부만 확인하며 2배·4배나 급소로 고정량을 증폭하지 않는다.

기술 우선도, 랭크/마비가 반영된 스피드, 동속 난수 순으로 행동한다. 먼저 쓰러진 쪽은 다음 행동을 수행하지 않는다. 명중·상태이상으로 행동 여부가 결정되고 PP는 실제 기술 실행 때 차감된다. PP가 전부 없을 때만 발버둥을 선택할 수 있다. 사용 가능한 지원 기술이 없는 대표 포켓몬은 배틀 시작을 거부하며 다른 대표를 선택할 수 있다. 상대에게 실행 가능한 구현 기술이 없으면 이유를 표시하고, 가짜 몸통박치기 반격을 만들지 않는다.

## 능력치 변화

공격·방어·특수공격·특수방어·스피드·명중률·회피율 랭크는 배틀 내부에서만 −6…+6으로 유지한다. HP·IV·기본 능력치를 덮어쓰지 않는다. 일반 능력치는 양수 `(2+n)/2`, 음수 `2/(2−n)`으로 보정하며, 명중/회피는 3을 기준으로 한다. 배틀 시작마다 초기화한다.

칼춤의 자기 공격 +2, 울음소리의 상대 공격 −1, 꼬리흔들기의 상대 방어 −1, 인파이트의 자기 방어/특수방어 −1, 차지빔의 확률적 자기 특수공격 +1 등 적용 대상과 확률을 데이터에서 읽는다. 랭크 한계에 도달하면 실제 변화량 0을 알린다. 성장(특수공격 +1), 실뿜기(스피드 −1), 작아지기(회피 +1), 달콤한향기(회피 −1), 반딧불(특수공격 +2)은 과거 값을 별도로 복원한다.

## 모듈과 연출

- `catalog.api`: 불변 카탈로그 계약과 검증. jOOQ 구현은 `catalog.infrastructure.persistence.query`.
- `battle.api.HgssCombatEngine`: 모듈 간 공개 계약. 순수 계산은 `battle.domain.HgssCombatRules`, 빈 연결은 `battle.application.HgssCombatService`.
- `gamesync.application`: 학습 대기열, 소유권·버전·PP 검증, 턴 실행 및 저장 오케스트레이션. JPA 저장·명령 receipt와 기존 트랜잭션 경계를 유지한다.
- HTTP 컨트롤러/요청/응답은 각각 `gamesync.api.controller`, `api.request`, `api.response`.

클라이언트는 서버 receipt의 상성·급소·명중 실패·랭크 변화 이벤트를 그대로 재생한다. 빗나가거나 무효인 공격에 타격 이펙트를 만들지 않는다. 무효인 공격은 "효과가 없는 것 같다…"만 표시하고 급소·분신 문구와 쓴 쪽을 포함한 부가 효과를 적용하지 않는다(원작 `MOVE_STATUS_DID_NOT_HIT`). 한 턴에 이미 보여 준 문구는 상대가 교체되거나 배틀이 끝날 때 결과 페이지로 다시 붙이지 않는다. 랭크 변화에는 상승/하락 이펙트와 실제 변화량을 표시한다.

참고: [PokéAPI 문서](https://pokeapi.co/docs/v2), [고정 CSV 원본](https://github.com/PokeAPI/pokeapi/tree/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv), [Smogon 4세대 계산 구현](https://github.com/smogon/damage-calc/blob/master/calc/src/mechanics/gen4.ts), [원본 배틀 스크립트](https://github.com/pret/pokeheartgold/tree/master/files/battledata/script).

[원작 프레임 비교 후속](../qa/2026-11-09-original-frame-reference.md): 해시가 일치하는 원본 빌드와 별도 초기화 도구로 네 기술의 양쪽 방향 7,200프레임을 확보했다. 역할의 원작 배경 픽셀에서 드러난 중간 팔레트 계수의 Swift 연산 우선순위 오류를 수정했다. 전체467개 기술·변형·결과의 프레임 일치는 아직 미검증이다.

원작 기술 스크립트의 재생은 두 VBlank당 한 메인 태스크 틱인 명목30Hz에 맞춘다. 원작 역할 팔레트 캡처의 네 화면 프레임 간격과 메인 루프 대기 순서로 확인했으며, 과거60Hz 재생 경로를 수정한다. 전투 결과·스크립트 프레임 번호·교체/등장 시계는 바꾸지 않는다.

Original-reference corrections: post-intro platforms are pixels in BG3, so they share its palette/scroll/replacement path. Animated native ghost tracks own Double Team/Minimize clone slots. Secret Power uses original grass-field script302 with its own move power. Move-background palette loading copies the first16 stored colours into bank9, including Confusion's dark group20 palette. [Expanded reference evidence](../qa/2026-11-09-original-frame-reference.md) covers978 renderer contexts; full combat-outcome and pixel parity remain unverified.

Selected [actual combat-outcome verification](../qa/2026-11-09-hgss-combat-outcome-reference.md) confirms miss/type-immunity animation gating. That audit initially demonstrated aggregated multi-hit damage. The [per-hit correction](../specs/2026-11-09-hgss-multi-hit-playback.md) now resolves independent hit damage and records ordered per-hit HP/substitute states on one dialogue page; PP and move-finish bookkeeping occur once. Presentation replays the immutable hit steps and stops at KO; Endure still records zero-HP-delta hits. Animated playback presents SPL particles and move OBJ sprites one main tick after their sampled state. The delay comes from comparing selected native background, particle and OBJ sequences with matched presentation RNG. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#display-timing-by-layer)

[전체 타임라인 입자·타이밍 검증](../qa/2026-11-09-hgss-frame-parity.md): SE 대기 시간의60→30Hz 단위 변환, 이동 방출기의 종료 순서, 곡선 시작 좌표, 회전 깊이·종료와 공중날기 초기 이동을 보정했다. 선정 장면의 모든 틱을 비교하며, 전체467개 기술의 픽셀 일치와 정확한 소리·울음 종료 시점은 여전히 검증 중이다.

후속 보정은 네이티브 태스크의 공용 인자 레지스터 덮어쓰기와 실제 방출기 종료에 따른 대기를 재현한다. 초음파·화염방사·마그마스톰의 배경 복귀 시점, 불대문자의 흰색 복귀를 수정했다. 원본 시트554개는 ROM 픽셀과 일치하며, 남은 가장자리·그래픽 평면 지연과 정확한 SE/울음 대기 시간은 [동일 QA 기록](../qa/2026-11-09-hgss-frame-parity.md)의 미완료 항목으로 유지한다.

Megahorn and Iron Tail run the original brightness task alongside their script commands. Giga Impact uses the original BG5 palette cycle. Assist's paws use integer OBJ sampling and the original overlap priority. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#megahorn-giga-impact-and-assist-follow-up)

Megahorn presents the preceding native lunge pose and accumulates the target shake offsets. Palette-based background returns start the reverse fade in the same callback that restores the stage. [Original frame verification](../qa/2026-11-09-hgss-frame-parity.md#lunge-and-return-fade-follow-up)

The ranked frame pass corrected native task retirement, picture and background display timing, five-bit palettes, OBJ mosaic, integer Pokepic bounds, and random draws for cylinder particles. [Full Release comparison and residual ranking](../qa/2026-11-09-hgss-frame-parity.md#full-release-rerun-and-ranked-fixes)

The native rotation and orbit waits observe task retirement on the following VM pass. Psychic displays HBlank scroll writes on the next scanline and publishes its distorted copy on the callback after construction. [Original frame verification](../qa/2026-11-09-hgss-frame-parity.md#double-edge-psychic-and-skull-bash-follow-up)

The fresh-corpus pass corrected palette-transition scroll and velocity timing, native affine display and retirement, and repeated managed-copy draw submissions. [Fresh OrbStack comparison](../qa/2026-11-09-hgss-frame-parity.md#fresh-orbstack-corpus-comparison-and-ranked-fixes)

Aqua Jet places its bounded emitters at their constructor positions along the attack path. Minimize uses the native copied sprite center, scale and OBJ sampling. Drill Peck and Tickle apply their picture motion after the native task starts running. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#aqua-jet-minimize-drill-peck-and-tickle-follow-up)

### 혼란 공통 애니메이션

기술93(염동력) 애니메이션과 혼란 상태 연출은 별개다. 상태 연출은 고정 HGSS 소스의 공통 스크립트6, SPA27 emitter5 및 원본 콜백을 사용한다. 혼란 부여·행동 판정·자해·해제는 sub0037–0040 순서를 따른다. 원본 효과음2001 반복 명령은 재생 스크립트에 보존하지만, 기존 제품의 오디오 보류 정책을 바꾸거나 WAV를 번들에 추가하지 않는다. 원작 전체 화면·실시간 프레임 일치를 검증했다는 의미는 아니다. [혼란 연출 명세](../archive/specs/2026-11-09-confusion-feedback.md).

Spit Up and Torment use the native callback phase and integer bounds for Pokepic scaling. Palette task 34 begins with its zero coefficient. Quick Attack and other users of its orbit task use the native OBJ copy timing and blend coefficients. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#spit-up-torment-flame-wheel-and-quick-attack-follow-up)

Bonemerang uses the original OBJ travel windows and displays the actor recoil after its callback. Double Team anchors managed copies to the native body center. Native blink cleanup restores picture visibility after Extreme Speed, and self-targeted emitter callbacks use their own axis table entries. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#bonemerang-double-team-extreme-speed-and-howl-follow-up)

Active background palette cycles can overwrite native flash fades. Brave Bird's projectile and impact use the measured display phase, Meditate and Facade follow native affine writes, and Baton Pass runs the ball's opening animation at its source speed. The palette reverse ramp and Disable copy retirement are checked against the original frames. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#thunder-brave-bird-meditate-baton-pass-and-facade-follow-up)

Scary Face advances its face animation at the original rate. Flail and Struggle reuse the native Pokepic rotation raster, Psywave restores the native travelling emitter's sine offset, and Force Palm reproduces the hand sprite's scanline sampling. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#scary-face-flail-psywave-struggle-and-force-palm-follow-up)

Magic Coat and Wring Out use native scanline sampling for their mirror and hand textures. Constrict uses signed OBJ transforms and the original coil draw order. Skull Bash uses native rotation sampling, and Return waits for its setup callback before moving the picture. [Frame comparison](../qa/2026-11-09-hgss-frame-parity.md#magic-coat-wring-out-constrict-skull-bash-and-return-follow-up)
