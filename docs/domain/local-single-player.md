# 로컬 싱글플레이 v0.1.0

## 승인된 온라인 연결 경계 (2026-11-09)

계정을 연결하더라도 성장·조우·싱글플레이 전투·포획은 로컬 판정으로 유지한다. 서버는 계정/세이브·동기화 및 캐주얼 PvP·교환을 맡는다. 로컬 포켓몬 사용은 승인됐고, 저장본 선택(A)과 동시 진행 합산(B)은 모두 검토 중이다. 현재 온라인 비활성/자동 이전 금지와 로컬 저장 격리는 그대로다. [책임 명세](../specs/2026-11-09-client-server-responsibilities.md) · [서버 구현 초안](../specs/2026-11-09-online-services-design.md).

[승인 명세](../archive/specs/2026-11-06-local-single-player-v010.md) · [실행 경계](../architecture/macos-runtime.md)

## 프로필과 데이터

별도 신규 프로필 한 개를 사용한다. 온라인 저장/계정/활동 큐는 보존하고 자동 이전하지 않는다.
저장은 schemaVersion 2의 봉인된 JSON이며 직전 정상본 `.backup`, 명시적 복원 전 원본 보관을 지원한다.
세이브에는 분석 전용 프로필(`analyticsProfile`)과 조우 연결 ID(`WildEncounter.analyticsID`), 최초 표시 확인용 마커 목록(`analyticsMilestones`, 최대 100개)이 옵셔널로 들어간다. 게임 규칙은 이 값을 읽지 않으며 복원·백업 복구에서 유지된다. 근거는 [지표 계측 계획](../plans/2026-11-11-product-value-metrics-instrumentation.md).
저장 실패 시 구매·도구 소비·배틀 결과를 발행하지 않는다. 로컬 데이터 편집을 막는 보안이나
미래 온라인 기록의 신뢰성을 보장하지 않는다.

## 활동과 성장

- 경험치: 펫 실행 중 시작을 확인한 Claude Code·Codex 작업의 유효 토큰 증가분을 반영한다. 작업 완료 후 5초 안에 기록된 마지막 사용량을 같은 작업으로 처리한다. 스타터 선택 전 기록은 소급하지 않는다. 레벨별 XP 비용과 진화·기술 습득 규칙을 적용한다.
- 작업 반응: [확인된 Claude Code·Codex 작업](../archive/specs/2026-11-11-confirmed-agent-activity.md)에만 춤을 표시한다. 전면 앱·유휴 상태는 춤이나 XP에 사용하지 않는다.
- 조우: 100 credit(10,000토큰) 또는 Desktop 인정 활동 180초의 진행률([기준 상향](../specs/2026-11-13-wild-encounter-token-threshold.md)). 한 조우분만 쌓고 종료 후 180초 간격을 둔다. 조우·전투·포획 정리 중에는 새 조우 진행을 적립하지 않는다.
- 새 레벨/진화 시 원래 IV·성격을 보존하며 종족값으로 능력치를 재계산한다. 살아 있는 개체는 최대 HP 증가분을 반영한다. 기절 개체는 레벨업으로 부활하지 않는다.

## 규칙과 전투

`local-species-v1`은 V2 종족값/성격, `local-battle-v1`은 V6 기술/상성,
`local-encounters-v1`은 badge-encounters-v1, `local-abilities-v1`은 기존 HGSS 특성 참조본이다.
런타임에 다운로드하지 않는다. 학습 기술/한국어 설명은 기존 번들 카탈로그를 유지한다.

스타터 IV는 0~31 난수, 야생 레벨은 전체 보유 포켓몬 레벨 중앙값 -4~0(짝수 개체 수는 가운데 두 레벨의 정수 평균, 2~100 범위로 제한 후 종별 최소 레벨 적용), IV는 능력치별 중앙값 ±5에서 범위 교집합으로 추첨한다.
배지별 희귀도·최소 레벨·미포획 전설 보장을 적용한다. 포획은 개체 ID/IV/성격/현재 HP·PP를 보존한다.
파티는 6마리다. 로컬 모험에서 파티가 가득 찬 상태로 잡은 포켓몬은 PC 보관함(18박스×30칸)으로 전송되고, 모든 박스가 차 있으면 볼을 던질 수 없다. 세이브 스키마 2로 올리면서 예전 세이브의 보류 포획과 7번째 이후 파티원은 박스 1부터 옮긴다. 박스에서는 회복하지 않는다. [PC 보관함 명세](../specs/2026-11-15-pc-storage.md).

배틀 패널은 512×768pt이며 다른 메뉴는 512×384pt 캔버스를 유지한다. 기술 카드 하단은 타입/PP의 독립된 영역이다.
기술 사용·상성·상대 행동은 각 대화 페이지로 표시하고 클릭/Enter로 넘긴다. 대화 중 다음 행동을 차단한다.
페이지마다 행동 직후 HP/PP를 표시하며, 모든 페이지를 읽으면 명령 화면으로 돌아간다.
앱 종료 시 이미 저장한 결과는 유지하고 읽던 대화만 다시 재생하지 않는다.
승리 경험치로 레벨이 오르면 배틀 안에서 레벨 안내 → 능력치 증가량/현재값 → 해당 레벨 기술 습득을 처리한 뒤 다음 경험치 구간이나 상대/종료로 진행한다. 기술이 4개 미만이면 바로 배우고, 4개이면 교체/포기 확인을 마칠 때까지 배틀 대화를 막는다. 선택 저장이 성공한 뒤 완료 메시지를 표시한다. [배틀 기술 습득](../archive/specs/2026-11-10-battle-move-learning.md).

전투 시작 때 난수 상태를 만들고 턴 결과와 함께 저장한다. 저장본 재시작은 같은 난수열을 이어간다.
스탯·타입 상성·자속·명중·우선도·스피드·급소·화상·주요 상태·능력치 랭크·PP·흡수/반동을 처리한다.
관동 8관장 파티, IV 15/중립 성격, 상대 교체, 쓰러진 아군 교체, 포기/재도전, 순차 배지를 지원한다.
관장 포켓몬은 포획할 수 없다. 관장전은 최초 배지 획득 승리에 [관장별 HGSS 계산식 상금](../specs/2026-11-09-hgss-gym-prize-money.md)을 함께 지급한다. 현재 Red/Blue 파티를 유지하며 일반 관장/독수는 마지막 멤버 레벨×120, 비주기는 로켓단 보스 분류로 마지막 레벨×180이다. 과거 배지 소급 지급·반복 파밍은 없다.

### 현재 전투 제한

Swift 로컬 엔진은 Kotlin 서버 엔진 전체 이식본이 아니다. 기본 공격·능력치·상태 처리 외에
씨뿌리기, 지속 회복, 방어막, 선공기, 충전/반동, 날씨와 조건부 위력을 지원한다.
현재 카탈로그 371개 모두 실행기에 연결되어 있으며 [기술별 지원 현황](local-move-support.md)에 처리 경로를 기록한다. 467개 원작 애니메이션 범위와 151종의 자연 학습 기술을 기준으로 한 전투 카탈로그 범위는 구분한다.
사용 가능한 기술이 없으면 발버둥을 제공한다. 수면 지속/연속기/상태 부가효과의 세부 판정과
서버 전투 이벤트 애니메이션까지 원작 또는 서버와 동일하다고 주장하지 않는다.
특성은 기존 참조본의 부유, 저수, 축전, 타오르는불꽃, 건조피부의 물/불 보정, 방음, 급소 방지,
틀깨기 범위를 처리하고 나머지는 효과 미지원으로 표시한다.

## 도구와 회복

기존 `StoreCatalog` 가격·레벨·배지 조건을 적용한다. 잔액 부족은 메시지로 안내한다.
회복 대상·기술을 고르며, 가득 찬 HP/PP 또는 맞지 않는 상태에는 도구를 소비하지 않는다.
전투 중 회복은 상대 턴을 소비한다. 포인트업은 전투 밖에서만 사용한다.
무료 회복은 파티 HP·PP·상태를 회복하고 1,200초 간격을 적용한다.

## 배포

빌드 버전은 0.1.0이다. GitHub 로그인·통신대전·기기 관리·서버 업데이트 UI/호출은 비활성이다.
온라인 코드를 삭제하지 않는다. 서명·공증·공개 업로드는 이 구현의 완료 조건이 아니다.

## 스타팅 성장 기준과 기술 학습 UI

첫 포켓몬 확정 시점의 토큰 합계를 생성 트랜잭션에 저장한다. 가방을 구경하거나 선택을 기다리는 동안 사용한 토큰은 새 포켓몬의 경험치에 포함하지 않는다. 확정 뒤 증가분부터 성장하며 기존 저장의 레벨은 자동 초기화하지 않는다.
기술 학습의 설명·교체·포기 확인은 같은 위치의 HGSS 패널 내용 전환으로 표시한다. ‘잠시 닫기’는 학습 대기를 보존하고 창만 숨기며, ‘아니요’ 뒤 포기를 확정하면 그 기술의 학습을 거절한다.

기술의 사용 가능 표시는 실행기 및 배틀 중 봉인·도발·앵콜 등의 조건과 동기화한다. 사용할 수 있는 기술이 모두 막혔으면 원래 PP를 임의로 소진하지 않고 발버둥을 제공한다. 기술 설명의 자료 버전과 내부 엔진 사유는 플레이 화면에서 표시하지 않는다.

### 기술 효과 확장 (2026-11-06)

씨뿌리기, 지속 회복, 보호/방어막, 선공기, 충전/반동, 날씨, 혼란/풀죽음, 비축/능력치 교환 및 조건부 위력을 추가했다. 당시 371개 중 281개를 실행했으며 남은 90개는 후속 2026-11-08 작업으로 구현했다. [기술별 지원 현황](local-move-support.md)을 기준으로 한다. 씨뿌리기는 대상 최대 HP의 1/8을 빼앗아 실제 감소량만 회복하며 풀타입·중복 부착에는 실패한다. 지속 효과는 배틀 저장에 포함되고 교대 시 개체 상태와 진영 방어막을 구분해 정리한다.

### 한국어 표시명

성격은 저장된 영문 식별자를 유지하고 `NatureDisplayName`으로 한국어 25종을 표시한다. 회복 대상 선택과 포켓몬 놓아주기에도 `PokemonDisplayName`을 적용한다. [표시명 수정 사양](../specs/2026-11-06-korean-display-names.md).

### 닉네임

로컬 모험의 포켓몬은 최대 10글자 닉네임을 가질 수 있다(HGSS 해외판 제한). 앞뒤 공백은 지우고, 비우거나 종 이름(한국어·영문)과 같게 입력하면 닉네임을 지운다. 진화해도 유지한다. 개별 포켓몬을 가리키는 표시·대사(`PokemonDisplayName.name(of:)`)는 닉네임을 쓰고, 종을 가리키는 곳(요약의 종 이름 칸, 야생 출현, 진화 후 종, 도감 등록, 스타팅 후보, 관장 파티)은 종 이름을 쓴다. 바꾸는 곳은 파티 선택 메뉴·PC 보관함 메뉴·포획 직후 질문이며, 배틀 중에는 바꿀 수 없다. 포획에 성공해 파티나 박스로 들어가면 질문을 저장해 두었다가 배틀 대화가 끝난 뒤 배틀 화면에서 한 번 묻는다(놓아주기 대기 중이면 묻지 않음). 닉네임이 없는 포켓몬과 기존 저장본의 형식은 바뀌지 않는다. 서버 모험에는 닉네임 명령이 없다. [닉네임 명세](../specs/2026-11-16-pokemon-nickname.md).

### 로컬 특성 지원

특성의 지원 여부는 서버의 effect 목록이 아니라 `LocalAbilityEffects.supported`로 판정한다. 기존 local-abilities-v1 저장도 실행 시 같은 판정을 적용하며 특성 ID/슬롯과 능력치는 변경하지 않는다. 현재 75종 모두 로컬 지원 경로에 연결되어 있으며 [전체 현황](local-ability-support.md)과 [검증 증거](../specs/2026-11-06-local-ability-effects.md)에 한계를 기록한다.

### 배틀 대화의 HP 표시

공격 결과는 먼저 로컬 저장에 확정하고, 첫 행동 대화에는 공격 전 HP도 전달한다. 화면은 기술 안내 후 HP를 단계적으로 표시하며, 그 동안 다음 대화 입력을 막는다. 이후 상성 결과와 다음 행동은 별도 대화로 진행된다. 표시 재생은 RNG·PP·아이템을 다시 소비하지 않는다.

### 반동·흡수에 의한 HP 변화

현재 자연 학습 카탈로그의 돌진36·지옥의바퀴66는 실제 피해의1/4, 이판사판태클38·플레어드라이브394·우드해머452는1/3의 반동을 최소1 적용한다. 상대의 남은 HP/분신 HP로 잘린 실제 피해를 기준으로 하며, 상대를 쓰러뜨려도 반동을 적용한다. 돌머리·매직가드는 일반 반동을 막지만 발버둥의 최대 HP1/4 반동은 막지 못한다. 반동으로 쓰러지면 상대는 행동하지 않는다. 일반 반동의 실패·무효/방어에는 반동 안내를 출력하지 않는다.

공격 피해와 반동/흡수의 HP 표시를 별도 대화 단계로 나눠 원인을 밝힌다. 공격 안내/상성 페이지에서는 공격 전 사용자 HP를 유지하고, 반동/회복 안내에서만 해당 HP를 스크롤한다. 점프킥·무릎차기의 충돌 피해도 별도 HP 단계이며 매직가드가 막고 돌머리는 막지 않는다. 이판사판 특성은 반동 기술뿐 아니라 이 두 기술도 강화한다. 충돌 피해는 기존4세대 가상 피해 절반/상대 최대HP 절반 상한을 유지하며사용자 최대HP 절반 규칙으로 바꾸지 않는다.

흡수 기술은 상대의 체력 흡수를 안내한다. 회복봉인은 회복만 막고 공격 피해는 유지하며, 해감액은 회복 대신 사용자 피해를 준다. 해감액 판정이 회복봉인보다 먼저이며 매직가드로 피해가 막히면 피해 안내도 출력하지 않는다. HP가 가득 찼을 때도 원작처럼 흡수 사실은 알린다. 한국어는 원작 메시지의 의미 번역이다. [반동 피드백 명세](../archive/specs/2026-11-08-recoil-feedback.md).

### 포획 연출과 결과

몬스터볼/슈퍼볼/하이퍼볼은 HGSS 정수 배율10/15/20, 남은 HP와 종별 포획률, 잠듦·얼음2배 및 마비·화상·독1.5배를 적용한다. FNV suffix 네 개의 상관된 하위16비트 대신 seed 하나로 시작하는 로컬 혼합 PRNG의 연속 UInt16 네 개를 비교한다. 공식 확률과 실제 seed 집합의 성공 빈도를 회귀 검증한다. 원작 PRNG를 재현한다는 의미는 아니며 기존 저장본/획득 포켓몬은 유지한다.

로컬 포획 결과는 한 번 저장한 receipt로 던지기→열림/흡수→닫힘/낙하→흔들림→탈출 또는 잠금을 재생한다. NARC8의 원작 세 볼 NCGR/NCLR/NCER/NANR 프레임을 사용하며 성공 시 실제 흔들림은3회다. 이동·확대축소 경로와 일부 타이밍은 재구성으로 원작 overlay07의 프레임 동일성을 주장하지 않는다. 모션 감소에서는 이동·회전·섬광을 줄이고 결과를 보존한다. 연출 중 입력은 잠그고 완료 시 결과 대사로 자동 진행한다. 실패는 흔들림0~3에 맞는 대사 후 상대 행동 한 번/턴 종료/명령 선택으로, 성공은 포획 결과와 최초 종의 도감 등록 안내로 이어진다. 성공 후 상대 공격은 없고 상대 이미지는 다시 나타나지 않는다. 재입력·저장 실패에는 추가 볼 소비가 없다.

한국판 영상에서 사용·0/1회 탈출·성공·등록 대사를 대조했다.2/3회 실패 대사는 원작 메시지 ID865/866의 의미 번역이며 한국판 원문 전사는 아직 미검증이다. 현재6마리 초과 시 놓아주기 정책을 유지하며 원작 PC 전송/닉네임 UI는 이번 범위에 추가하지 않았다(이후 PC 전송은 [PC 보관함](../specs/2026-11-15-pc-storage.md), 닉네임은 [닉네임 명세](../specs/2026-11-16-pokemon-nickname.md)에서 추가). [포획 수정 명세](../archive/specs/2026-11-08-hgss-capture-playback.md).

### 상태이상 결과 대화

독가루·저리가루·수면가루·도깨비불·혼란 변화기는 이미 같은 상태, 다른 주요 상태, 타입 면역, 특성, 분신, 신비의부적의 적용 불가 이유를 별도 페이지로 알린다. 실패에는 성공 연출을 재생하지 않으며 PP·상대 행동·턴 종료 처리는 그대로 진행한다. 공격 기술의 상태 부가효과가 막히면 피해는 유지하고 별도의 실패 대사는 생략한다. 상태 부여 성공과 상태 표시는 결과 페이지부터 표시한다. 독·화상 턴 종료 피해도 원인을 명시한다.

HGSS 원작 스크립트의 명중/방어 판정 우선순위와 변화기 타입 판정(전기자석파 예외), 뽐내기/부추기기의 능력치 상승→혼란 순서를 대조했다. 한국어는 공개 en_US 메시지의 의미 번역이며 한국판 원문 전사는 검증되지 않았다. 범위와 근거: [상태 대화 수정 명세](../archive/specs/2026-11-08-hgss-status-dialogue.md).

### 관장 승리 대화

승리 안내 → 관장별 패배 인정 대사 → 상금 지급 → 배지 획득을 각각 별도 페이지로 표시한다. 현재 초기 관동 관장 구성(독수·비주기)을 유지한다. HGSS의 대화 흐름을 참고한 한국어 각색이며 한국판 원문 전사가 아니다. 대화 진행은 배지·상금을 재지급하지 않는다. 참고: https://bulbapedia.bulbagarden.net/wiki/Brock/Quotes#Pokémon_HeartGold_and_SoulSilver

### 로컬 기술 연출

로컬 대화 단계는 실제 기술 사용 안내와 행동 주체·충전/발사 구분을 전달한다. 잠듦·마비 등으로 행동하지 못하면 선택 기술의 연출을 표시하지 않는다. 원작 스크립트의 선택된 연출이 끝난 뒤 HP를18프레임 동안 표시하며, 연출 재생은 전투 난수를 다시 계산하지 않는다. 원작 전체 프레임 동일성은 아직 검증하지 않았다.

### 배틀 대기 화면

배틀 결과 대화가 모두 끝나고 상대가 없으면 과거 `game.message`를 재출력하지 않는다. 야생 배틀 화면에는 대표 포켓몬, 다음 만남 대기 안내, 메뉴 복귀를 표시한다. 대기 화면은 배틀과 같은 구성을 쓴다: 위 화면은 배틀 배경의 내 쪽 발판에 대표 포켓몬을 세우고 상대 발판을 비워 두며, 배틀 대화창에 대기 안내를 표시한다. 아래 화면은 배틀 명령 화면에 파티 볼과 메뉴 버튼 하나만 두고, Enter나 Esc로도 메뉴를 연다(2026-11-14). 배틀이 끝난 뒤(승리·전멸 모두) 이 대기 화면은 배틀과 같은 위아래 2화면 크기로 유지하며, 사용자가 메뉴로 나갈 때만 패널 크기가 바뀐다. 전멸 후 전원 회복이 끝나도 포켓몬 목록으로 자동 이동하지 않는다(2026-11-13). 관장 승리·배지 대화는 해당 배틀 대화 큐에서만 표시한다.

### 회복 도구 화면 (2026-11-07)

회복 대상은 기존 도트 포켓몬 목록으로 표시한다. HP 도구는 대상을 선택해 사용하고, PP 도구는 포켓몬 선택 후 기술명·현재/최대 PP를 확인하고 기술을 선택한다. 저장 결과가 갱신되면 HP·PP 숫자를 600ms 동안 보간하며 표시만 변경한다. 사용 가능 여부와 도구 소비는 기존 도메인 검증을 따른다. 패널 위치 갱신에서는 화면 루트를 재설정하지 않고 프레임이 달라질 때만 창을 재배치한다.

가방의 빈 포켓은 별도 안내창 없이 빈 슬롯을 표시한다. 좌우 방향키는 볼·회복·PP 포켓을 순환하고 상하 방향키는 포켓 안 도구를 선택한다. PP 대상 질문은 “어느 기술에 사용할까요?”로 표시한다. 활동 갱신으로 내용이 바뀌어도 동일 크기의 열린 패널은 다시 위치 계산하지 않는다.

회복 화면은 방향키·Enter·Esc 입력을 지원한다. 경험치 등 일반 프로필 갱신은 회복 연출을 시작하지 않고 HP·PP 변화만 연출한다. 검증: macOS 전체 240개 테스트 통과(`/tmp/recovery-complete-test.log`), 최종 Release 빌드 통과(`/tmp/recovery-complete-build.log`). 실제 QA에서 Enter로 PP 기술 선택·사용, PP 3→중간값→13, 수량 2→1 및 조사 표시를 확인했다. 에이전트 토큰 갱신에 의한 깜빡임 조건 전체의 실기 재현은 미완료다.

### 방향키 탐색 보완

가방은 좌우로 포켓을 순환하고 상하로 도구 전체를 순환한다. PP 기술 목록은 네 방향 모두 이전/다음 사용 가능 기술을 순환하며, PP가 가득 찬 기술은 건너뛴다. 처음 진입 시 첫 사용 가능 기술에 초점을 두고 마우스 선택도 같은 커서에 반영한다. 회복 포켓몬 목록은 사용할 수 없는 대상을 건너뛰며 기존 2열 위치 관계를 유지한다. Enter는 현재 선택만 실행하며 길게 눌러도 반복 소비하지 않는다.

회복 화면은 전체 캔버스와 단일 결과 대화창을 사용한다. 관장전 포기 후 배지로 복귀하며, 복원과 포기는 도트 확인 패널에서 실행한다. 구매 완료 후 Enter는 확인으로 복귀한다. 스타팅 확정의 토큰 기준 수집은 UI 스레드 밖에서 수행하며 중복 생성을 차단한다. 검증 및 미완료 실기 항목은 [UX 점검](../qa/2026-11-07-local-ux-audit.md)을 참조한다.

데스크톱 펫의 활동 중 춤은 0.36초 주기, 높이 6px, 기울기 4도를 유지하되 시간 기반 프레임으로 표시한다. 상태 갱신 때 반복 애니메이션을 재등록하지 않는다. 동작 줄이기 설정에서는 정지한다. 회복 목록 아이콘은 28px 크기(최대 폭 32px)를 사용한다.

### 자동 저장 전용 UI

수동 백업 내보내기·불러오기는 설정과 첫 모험 화면에서 주석 처리해 숨긴다. 구현과 내부 직전 정상 저장본은 보존한다. 저장 성공 후에만 메모리 상태를 공개하며 실패한 구매/도구 사용은 소비하지 않는다. 오류 화면의 저장 다시 확인은 행동을 재실행하지 않고 현재 저장을 확인한다. 시작 시 읽기가 차단된 상태라면 원본을 덮어쓰지 않고 정상 저장본을 다시 읽은 뒤 저장 성공 시 차단을 해제한다. 새 스키마/온라인 저장은 자동 변환하거나 덮어쓰지 않는다.

### 원작 기술 재생기 연결

467개 기술 스크립트와 사용되는419개 SPA 프로그램, 원본2D 스프라이트·배경을 변환했다. 앱은 스크립트의 방출기 선택·대기·콜백과 소스 입자 시뮬레이션·카메라·일부 네이티브 태스크를 재생한다. 원작200입자/20방출기 제한은 매니저별로 적용한다. 연출은 저장된 피해·PP와 분리한다. 솔라빔의 충전/발사는 별도 variant이며 PP를 중복 소비하지 않는다.

HUD는 원작 OAM우선순위에 맞춰3D 파티클 앞에 그린다. 솔라빔 수직 빛기둥은 원작 데이터이며 방향을 임의 보정하지 않는다. 팔레트 점멸·일부 추가2D 태스크·텍스처 샘플링·깊이 클리핑·기본 복제 슬롯을 이식했다. 네이티브/2D 태스크·배경 래스터·복제 슬롯을 포함한467개 원작 스크립트의 양방향 렌더링을 검증했다. 모든 원작 영상과의 프레임 단위 정량 대조는 미완료이며, 음향은 사용자 결정으로 후순위다. 전체 원작 재현으로 설명하지 않는다. 현재 구현과 검증 범위는 [원작 연출 사양](../specs/2026-11-07-hgss-original-move-animations.md)과 [E2E 기록](../qa/2026-11-07-hgss-native-animation-e2e.md)에 기록한다.

### 요약·학습 화면과 펫 크기

데스크톱 펫은120×112캔버스와144×156표면(위쪽 12pt는 야생 출현 느낌표용 여백)을 사용하며 진화 전후 면적 비율을 유지한다. 상태 화면은 데스크톱 축소율을 공유하지 않고 원본80px앞모습을160px이내로 표시한다. 진화 장면은 원작 HGSS 주 화면을 2배로 그린 512×384 캔버스 하나를 쓴다([진화 자료](../HGSS_EVOLUTION_REFERENCE.md)).

기술 교체는 HGSS원본NARC162map10의5행 배경·좌표를 사용한다. 안내/확인은 기존 화면 위 하단 대화창과 예/아니요 메뉴로 표시한다. 저장에 반영된 변경만 잊기/배우기 완료 페이지로 알리고, 다음 학습 대기는 완료 안내 이후에 표시한다. [설계·검증](../specs/2026-11-07-summary-learning-layout.md).

### 배틀 경험치와 능력 변화 피드백

[승인 정책](../archive/specs/2026-11-07-battle-feedback-and-experience.md)에 따라 기존 토큰 성장과 저장된 레벨·진행률은 유지한다. 상대 한 마리를 쓰러뜨릴 때 HGSS 종별 기본 경험치×상대 레벨÷7을 버림하고, 해당 상대와의 배틀에 등장한 살아 있는 포켓몬 수로 나눈다. 관장전은 분배 후 1.5배를 적용한다. Lv.100은 분배 인원에 포함하되 보상은 받지 않는다. 포획·도주에는 처치 보상이 없으며, 상대가 교체될 때 참여 기록을 새로 시작한다. 원본 성장곡선의 다음 레벨 경험치 구간을 기존 100단위 진행률로 변환하고 원본 XP 잔여량을 보존한다.

능력 변화는 기술 사용 다음 대화에서 실제 변화량으로 표시한다. 능력치가 한계에 도달했거나 변화가 막힌 경우 성공 이펙트를 표시하지 않는다. 공통 능력 상승·하락 연출은 원본 스크립트12·13과 빨강 상승/파랑 하락 패턴을 사용한다. 기술의 반투명 도형은 DS의 불투명/반투명 렌더 단계를 구분해 원본 깊이 순서를 보존한다.

야생 로컬 배틀의 포켓몬 메뉴도 교대 화면을 사용한다. 교대는 상대 행동을 소비하며, 교대 전후 개체를 해당 상대의 경험치 참여 기록에 포함한다. 처치 뒤 경험치 페이지에서는 기절한 상대 모습을 다시 표시하지 않는다. 경험치 바는 필드에 있는 포켓몬만 움직이고, 필드에 없는 참여 포켓몬은 문구만 나온다. 그 포켓몬이 레벨업하면 능력치 창 위에 아이콘·이름·레벨 명판을 붙인다([2026-11-15 spec](../specs/2026-11-15-gym-victory-and-benched-exp.md)). 오래된 로컬 기술 메타데이터는 현재 전투 구현 여부와 다시 동기화하며, 서버 권한 데이터는 변경하지 않는다.

### 전체 기술 후속 구현 (2026-11-08)

자연 학습 카탈로그의 371개 기술에 실행 경로를 연결했다. 순간이동과 나머지 공격31·보조27·제어31개 효과를 포함하며, 더블배틀 전용 기술은 싱글배틀에서 원작의 실패 처리를 따른다. 변신·흉내내기·타입/특성 변경은 배틀 전용 저장 스냅샷으로 관리하며 교대·종료 시 영구 개체 정보와 PP 소비 이력을 복원한다. 잠꼬대·손가락흔들기 등 호출 기술은 호출자의 PP만 소비하고 별도 사용 페이지/애니메이션을 생성한다. 압정·독압정·배턴터치·치유소원·강제 교대와 지연 피해는 실제 교대·턴 종료 흐름에 연결한다.

음향 변환기와 비활성 재생 코드는 보존하지만 현재 번들에는 음원을 포함하지 않는다. 스크립트 대기는 길이 메타데이터를 사용하며 실제 음향 재생은 아래 보류 결정을 따른다. 기술별 원본 HUD 표시 플래그를 사용한다. 전체 영상 프레임 동일성 검증은 실제 렌더링 실행 검사와 별도다.

음향은 2026-11-08 사용자 결정으로 후순위다. 현재 앱·DMG에는 WAV/SDAT 음향 파일을 포함하지 않고 재생하지 않는다. 원본 스크립트 대기 시간은 작은 `HGSSMoveTiming.json`으로 유지한다. 생성 스크립트와 비활성 재생 코드는 향후 추가를 위해 보존하며 생성 음원은 무시되는 `build/hgss-deferred-audio`에만 둔다.

부활 아이템: 기력의조각(1,500), 부활초(2,800)는 회복 포켓에서 기절한 보유 포켓몬에게 사용한다. 각각 최대 HP 절반(소수점 버림, 최소 1)과 전체를 회복하며 PP는 바꾸지 않는다. 정상·미소지·잘못된 대상에는 수량과 턴을 소비하지 않는다. 둘 다 배지 0개·Lv.5부터 로컬 프렌들리숍에서 판매한다. 배틀 중에는 살아 있는 대표 포켓몬을 유지한 채 기절한 동료를 회복하면 상대가 한 번 행동한다. 강제 교대 대기 중에는 먼저 교대한다. 부활초 친밀도 감소는 미구현 친밀도 시스템 범위이며 이번 부활 기능에는 포함되지 않는다.

### 포켓몬 교대 연출

로컬 교대는 저장이 한 번 성공한 전후 개체 스냅샷으로 회수→체력창 퇴장→볼 투척·개방→포켓몬 등장→체력창 진입을 재생한다. 상대 행동 및 등장 시 압정·특성 처리는 등장 뒤 별도 페이지로 이어진다. 기절 교대와 배턴터치는 회수를 중복 재생하지 않으며, 강제 교대는 퇴장 뒤 새 개체를 등장시킨다. 교대 거절에는 연출을 만들지 않는다. 연출 중 재입력을 차단하며 볼을 소비하거나 전투 결과를 다시 계산하지 않는다.

HGSS sub0009/sub0091의 등장 후72프레임 대기 순서와 기존 NARC8 볼 셀을 사용한다. 궤적·축소·섬광은 현재 렌더러용 재구성이며 원작 overlay07과 프레임 단위 동일성을 보증하지 않는다. 모션 감소에서는 이동·섬광을 생략/축소한다. 새 포획 개체는 captureBall을 저장하고 오래된 개체는 몬스터볼로 표시한다. [교대 명세](../archive/specs/2026-11-09-hgss-switch-animation.md).

### 전멸과 회복 복귀

모든 보유 포켓몬이 기절하면 야생전과 체육관전 모두 마지막 기절→사용 가능한 포켓몬 없음→상금 손실(0이면 생략)→말줄임→배경 팔레트 전환→“눈앞이 깜깜해졌다!”→복귀 안내→전원 회복 순서로 진행한다. 소지금 손실은 HGSS 최고 파티 레벨×4×배지 계수[2,4,6,9,12,16,20,25,30]이며 배지 수는8까지, 손실은 보유 금액까지다. 기존 야생10%·체육관 무손실/미회복 분기를 대체한다. 살아 있는 동료가 있으면 기존 교대 화면을 유지한다. 전원 기절과 상대 동시 기절은 패배로 끝내며 경험치·승리 상금·배지를 지급하지 않는다.

임시 변신/기술을 복원한 뒤 모든 포켓몬의 HP·PP·주요 상태를 회복하고 배틀을 종료하는 결과를 한 번 저장한다. 저장 실패에는 손실·회복·대사를 공개하지 않고, 재입력/대화 재생/재실행은 손실을 추가 적용하지 않는다. 회복 대기 중에는 새 명령을 차단한다. 회복 완료를 확인하면 회복된 포켓몬 리스트로 복귀한다. 무료 휴식 쿨다운과 토큰 성장 정책은 유지한다.

원작 BattleLose/DF0·DF1의 두 번에 걸친 흰색 팔레트 전환(대화창 보존 후 함께 전환)과 blackout.c의 흰 복귀 안내·8프레임 암전 흐름을 현재 패널에 적용한다. 오디오·필드/센터 이동·간호사 스프라이트는 포함하지 않는다. 플레이어 이름과 센터 위치가 없는 현재 앱용 한국어 각색이며 한국판 원문 전사나 전체 원작 필드 재현을 의미하지 않는다. [명세](../archive/specs/2026-11-09-hgss-blackout.md).

2026-11-09 후속 검증: 격리 앱에서 야생/체육관 전멸·회복, 체육관 재도전, 바톤터치, 체육관 강제 교체와 상대 교체를 확인했다. 바톤터치의 건강한 교체 대상 선택에서는 기절 안내를 표시하지 않는다. [검증과 남은 원작 비교 범위](../qa/2026-11-09-battle-follow-ups.md).

기술 복제 외형 후속 보정: 역할놀이의 복제 높이는 현재 표시되는 대상의 임시 종·성별을 사용하고, 분신·작아지기 잔상도 표시 외형의 그림을 사용한다. 원래 개체 이름을 변경하지 않는다. [원작 소스 점검과 회귀 근거](../qa/2026-11-09-move-visual-audit.md).

### 포켓몬 출현 자세와 모션

관동 151종은 원본 NARC180의 앞·뒤 자세 스크립트와 NARC90 모션 데이터를 사용한다. 초기 조우·관장 첫 등장·교대 시 들어오는 쪽에만 별도 출현 시계를 부여하고, 종별 자세·모션이 모두 끝날 때까지 재생한 뒤 기본 자세로 복귀한다. 공격·날씨의 공통 프레임 값은 출현 애니메이션을 다시 시작하지 않는다. 모션 감소에서는 기본 자세를 유지하고, 원본 데이터가 없으면 기존 정지 스프라이트로 대체한다. 원본 두 자세의 80×80 캔버스와 가능한 성별 차이를 보존한다.

추출은 고정된 원본 자료와 HGSS 명령표에 대조한 호환 인터프리터를 사용한다. 앱은 변환된 유한 프레임 데이터만 읽는다. 원작 게임 실행 영상과 전체 전환 연출의 프레임 단위 동일성을 뜻하지 않는다. [명세](../archive/specs/2026-11-09-hgss-pokemon-entry-playback.md), [검증 범위](../qa/2026-11-09-hgss-pokemon-entry-playback.md).

다단 공격의 고정2회·가변2~5회 계열은 명중 판정과 PP 소비 후 각 타격의 피해·급소와 기존 적용 가능한 타격 후 효과를 개별 계산한다. 결과는 한 대화 페이지의 `LocalBattleStep.hitSteps`에 순서대로 보관하고, 화면은 타격별 HP·분신 상태를 재생한다. 기절하거나 접촉 효과로 공격자가 잠들면 남은 타격은 중단하며, 버티기로 HP가1에 남아도 성공한 타격의 연출은 유지한다. 재생·대화 진행은 전투 난수나 PP를 다시 소비하지 않는다. [명세](../specs/2026-11-09-hgss-multi-hit-playback.md), [검증](../qa/2026-11-09-hgss-multi-hit-playback.md).

### 기절 후 대기 화면과 대표 펫 표시

기절 연출 뒤 대화 큐가 비거나 배틀 창을 다시 열어도 HP0인 개체의 스프라이트와 체력창은 복귀하지 않는다. 기절한 개체에 행동을 묻는 대신 쓰러졌다는 결과를 유지하고, 살아 있는 동료를 선택하면 기존 등장 연출로 이어진다. 기절 연출은 몸체 퇴장 뒤 체력창이 퇴장하며, HP0 상태의 공격/기절 연출 자체를 전역으로 숨기지 않는다.

배틀 중 대표가 기절하면 자동 교대하지 않고, 기절 연출·대화 뒤 살아 있는 파티원을 사용자가 고를 때까지 기존 `faint` 교대 대기를 유지한다. 선택 화면은 기절한 개체를 비활성화하고, 마우스나 방향키·Enter로 선택한 동료만 기존 등장·특성·경험치 참여 흐름에 연결한다. 강제 교대에 상대 추가 행동·PP·날씨/잔여 효과 턴·회복을 부여하지 않는다. 등장 시 압정으로 선택한 개체도 쓰러지면 다시 사용자 선택을 기다리고, 생존자가 없으면 기존 전멸·회복 흐름을 따른다. 앱 재실행·저장 재시도도 자동 선택이나 기절/등장 연출 반복 없이 선택 대기를 보존한다. 전투가 이미 끝난 경우의 건강한 바탕화면 대표 자동 선택과 HP0 개체의 수동 대표 선택 금지는 유지한다. 선택 대기 중 바탕화면의 기절한 대표는 회색 정지 모습과 `기절` 배지를 표시하고 클릭은 유지한다. [수동 교대 명세](../archive/specs/2026-11-09-manual-faint-replacement.md), [기절 표시 명세](../specs/2026-11-09-fainted-battle-idle.md).

공격·효과 결과에서 HP0이 되어도 예정된 기절 연출 전까지는 몸체를 유지한다. 기절 페이지의 시작은 연출0프레임, 완료는 마지막 퇴장 프레임을 사용하며, 경험치·다음 대화에서 몸체나 체력창을 다시 표시하지 않는다. 기절 재생은 상대 대기17ms 누적 대신 절대60Hz 마감 시각을 따른다. 동시 KO 뒤 대표가 바뀌어도 승리 대사는 마지막 전투 스냅샷으로 표시해 새 대표가 등장 연출 없이 빈 배틀장에 나타나지 않게 한다.

### Entry ability timing (2026-11-09)

Local wild/gym starts and living replacements resolve entry abilities before accepting the next move. Send-out receipts precede replacement ability dialogue; initial entry dialogue waits for the entrance animation. Per-side `ability-entered` flags persist with the atomic game save, so selecting a move or reopening the app does not replay Intimidate. Old saves missing flags reconcile once on load/retry before move selection. No PP, RNG or turn is spent by that reconciliation. Combat retains an idempotent fallback for standalone/legacy callers. See [entry timing spec](../archive/specs/2026-11-09-entry-ability-timing.md).

### Experience playback and battle exit (2026-11-09)

Each KO reward receipt carries its recipient snapshot. Presentation fills that recipient's HUD rail while retaining the field actor, including switched-out participants; completed level rails hold before resetting and the level display advances with the rail. Input waits for playback to finish. Final result/leader/prize/badge pages precede one automatic 24-frame black fade across both screens; intermediate gym KOs do not fade out. Successful capture, escape and forfeit share the ending fade; all-party defeat retains its existing blackout. Reduced Motion settles XP immediately and minimizes the exit fade. Playback does not modify the saved award or recalculate XP. See [XP/exit spec](../archive/specs/2026-11-09-battle-experience-exit.md).

### Fight while rampaging (2026-11-09)

During a valid local rampage lock, Fight continues the locked move directly for both click and keyboard selection. Thrash, Outrage and the existing same-state Petal Dance use this path. PP0 is allowed during continuation; duration, first-use-only PP consumption and completion confusion remain domain-owned. When the lock expires or is interrupted, the normal move grid returns. See [Fight action spec](../archive/specs/2026-11-09-rampage-fight-action.md).

### Other forced Fight actions (2026-11-09)

The shared forced-action policy extends Fight's click/Enter continuation to Rollout/Uproar and a valid stored two-turn attack. Recharge is a distinct action with no selected move: it performs the existing rest receipt and opponent action without player PP consumption or attack animation. Normal PP validation remains for uncommitted moves; continuations validate their stored slot/move identity and may complete at PP0. Faints, forced replacement and ended/interrupted state return to ordinary selection. See [forced action spec](../archive/specs/2026-11-09-forced-battle-actions.md).

### Desktop pet interaction and encounter alert (2026-11-09)

A single exclusive drag-or-tap gesture separates pet movement from opening/closing the panel. Drag/drop never toggles it; a short click or accessibility press does. The encounter alert uses the original HGSS field texture with its outlined tail, integer scaling and transparent margins, keeping it complete on light/dark backgrounds. It follows the pet's visible silhouette: its frame reaches 12pt past the sprite's visible right edge and the bubble rests 15pt above whatever sprite pixels lie under it, so small and large Pokémon keep the same distance. It never goes closer than 1pt to the top or 10pt to the trailing edge of the unscaled pet surface, which is 12pt taller than the sprite area so the emote clears tall Pokémon. It scales with the pet and keeps the same relative spot at every pet scale (2026-11-16; previously a fixed 6pt corner inset on a 144pt-tall surface). The main menu omits its redundant `화면으로` header action; Esc/close/footer navigation and ordinary-screen `메뉴` remain. See [desktop interaction spec](../archive/specs/2026-11-09-pet-drag-and-alert.md).

### Local wild entry before commands (2026-11-09)

Entering the visible local battle surface for a healthy pending encounter plays entrance and automatically commits its start/entry abilities before enabling commands. A separate red `배틀 시작` click is no longer required for this local flow. Party/menu viewing alone does not start encounters. Interrupted previews complete on reopening; active battles and Fight do not replay entry abilities. Connection/update/hidden overlays block auto-entry and existing save failure/retry behavior remains. See [visible entry flow spec](../archive/specs/2026-11-09-wild-entry-before-fight.md).

### 혼란 상태 연출 (2026-11-09)

로컬 전투는 HGSS 공통 애니메이션6(files/a/0/6/1 member6)의 노란 오리 파티클을 기존 원본 재생기로 표시한다. 혼란 부여는 연출→부여 메시지, 행동 시에는 혼란 메시지→연출→기술 또는 자해 메시지→피격 점멸→HP 감소 순서다. 아군과 상대 모두 해당 개체를 기준으로 표시하고, 역린/난동 종료도 부여 연출을 사용한다. 해제·재부여 실패에는 이 효과를 재생하지 않는다. 표시 정보는 일시적인 행동 결과로 전달하며 저장 형식과 혼란 확률/피해는 유지한다. 동작 줄이기는 고정 프레임을 짧게 표시한다. [명세와 원작 근거](../archive/specs/2026-11-09-confusion-feedback.md), [검증 범위](../qa/2026-11-09-confusion-feedback.md).

### 날씨 턴 연출 (2026-11-11)

날씨 기술 성공 페이지는 날씨별 시작 대사를 쓴다. 턴 끝 처리는 원작 UFC→UMC 순서대로 날씨를 특성 턴 종료·독/화상·씨뿌리기 등 개체별 잔여 효과보다 먼저 처리한다. 남은 턴이 1이면 피해 없이 종료 대사만 보여 주므로, 사용 턴을 포함한 5턴 동안 잔여 효과는 4회다. 그 외에는 지속 대사가 나오고 15틱 뒤 원작 공통 애니메이션(비19·싸라기눈20·모래바람21·쾌청22)을 플레이어 쪽 개체 기준으로 재생한다. 이어서 스피드 순서(동속이면 플레이어 먼저, 난수 미소비)로 피해 대사, 15틱 대기, 깜빡임, HP 감소를 보여 준다. 날씨부정은 지속 대사와 애니메이션은 유지하고 효과만 막는다. 상시 날씨 오버레이는 없으며 동작 줄이기에서는 애니메이션과 깜빡임을 생략한다. 한국어 대사는 한국판 원문과 대조하지 않았다. [명세](../archive/specs/2026-11-11-hgss-weather-presentation.md).

### Evolution text localization (2026-11-09)

진화 시작 문구의 포켓몬 이름도 `PokemonDisplayName`으로 표시한다. 진화 완료 문구와 동일하게 한국어 이름을 사용하며, 내부 종 식별자는 번역하지 않는다. 진화 취소 문구("어라…? {이름}의 변화가 멈췄다!")도 같은 이름을 쓴다.

배틀·진화 연출은 실제 시간 기준으로 재생한다. 한 프레임을 그리는 데 시간이 더 걸리면 지나간 프레임을 건너뛰어 전체 길이를 유지하고, 마지막 프레임은 항상 보여 준다.

진화는 직접 시작하지 않는다. 배틀 중 레벨업이면 그 포켓몬의 경험치·레벨업·기술 습득 대사 직후(다음 상대가 나오거나 배틀이 끝나기 전), 배틀 밖 레벨업이면 펫을 클릭해 패널을 열 때 진화 장면이 자동으로 열리고, 대기 중인 포켓몬을 파티 순서대로 한 마리씩 처리한다. `⌘C`로 거절하면 다음 레벨업 때 다시 제안하고, 종 변경 전에 패널을 닫으면 보류되어 다음에 열 때 다시 재생한다. 배틀 중 진화는 받은 피해와 배틀 한정 상태(변신 등)를 유지한다.

### 배지 케이스 표시 (2026-11-09)

배지 케이스는 관동 배지 8개를 남색 케이스에 4×2로 표시한다. 획득한 배지는 원래 색, 미획득 배지는 어두운 실루엣, 다음 도전은 깜빡이는 볼 골드 테두리로 구분한다([레이아웃 명세](../specs/2026-11-15-badge-case-layout.md)). 아래 카드는 다음 관장·상대 포켓몬 수만큼의 몬스터볼과 마릿수·최고 레벨·첫 승리 상금·대표 레벨을 보여 주고(상대 포켓몬의 종은 배틀 전까지 보이지 않는다, 2026-11-16 사용자 요청), 8개를 모두 모으면 관장 8명 줄을 표시한다. 이름·관장·해금 조건은 접근성 설명과 도움말에도 유지한다. 다음 관장을 한 번 표시하고 `도전`으로 시작하며 기존 순차 해금·도전 조건은 그대로다. 반복 잠금 문구와 긴 설명은 제거했다. [화면 정리 명세](../specs/2026-11-09-badge-case-simplification.md). 관장전에서 이기면 배틀 대화 뒤 배지 획득 화면이 한 번 나오고, **관장 선택**(Enter)으로 이 배지 케이스에, **메뉴**(Esc)로 메인 메뉴에 간다([2026-11-15 spec](../specs/2026-11-15-gym-victory-and-benched-exp.md)).

### 메뉴 활동 알림

주 메뉴의 배틀 버튼은 새 야생 출현·진행 중·배틀 기술 습득을 구분하고, 포켓몬 버튼은 배울 기술 수를 표시한다. 진화 대기는 메뉴·포켓몬 화면에 표시하지 않는다. 배틀 대화 큐에 속한 기술은 포켓몬 알림에 중복 집계하지 않는다. 현재 상태에서 계산하므로 메뉴를 열었다고 지워지지 않고 실제 처리 후 사라진다. 메뉴 하단에도 대기 활동을 짧게 안내한다. 일반 기술 습득창은 포켓몬 화면에서 열리며 메뉴나 배틀 진입을 가리지 않는다. [메뉴 알림](../archive/specs/2026-11-10-menu-attention.md).
