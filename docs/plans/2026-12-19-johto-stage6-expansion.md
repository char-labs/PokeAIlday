# 성도 6단계: 알, 안농, 낮과 밤

명세: [2세대(성도) 확장](../specs/2026-12-17-johto-generation.md) 1절(안농), 9절(알), 10절(낮과 밤), 작업 순서 6. 5단계: [상대](2026-12-18-johto-stage5-opponents.md).

**원작 근거:** pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`. 부화 장면은 overlay 95 `HatchEggApp`(에셋 `HGSSEggArtwork/HGSSEggHatchTimeline.json`에 추출됨). 부화 주기는 개인 데이터(`personal`)의 egg cycles, 알 메모 문구는 요약 화면 메시지 뱅크에서 찾아 함수·파일 이름을 적는다. 찾지 못한 것은 "원작 근거 없음"으로 적고 알린다.

**범위 밖:** 키우미집 교배와 알 기술, 알을 PC에 맡기기, 안농 완성 보상(명세 결정 15 "추후 논의"), 온라인 기능.

## 정한 것

### 시작 전 답(2026-12-19 사용자)

| 항목 | 결정 |
| --- | --- |
| 알 받기 | 라운지 직원에게 받는다. 부화하면 바로 다시 받을 수 있다 |
| 부화 토큰 | 원작 부화 주기 × 유효 토큰 3,000개. 피츄·삐·푸푸린·토게피(10주기) 30,000개, 배루키·뽀뽀라·에레키드·마그비(25주기) 75,000개. 야생 조우 한 번이 30,000개다 |
| 동시에 가질 알 | 1개 |
| 교환 | 알은 교환에 내놓지 않는다. 부화한 뒤에는 보통 포켓몬처럼 교환한다 |

### 추천대로 둔 것(목업 승인 때 함께 확인)

- 알을 받는 시점은 관동 배지 3개부터다. 아기 포켓몬이 야생에 나오는 배지와 같다.
- 8종은 같은 확률로 정한다. 알을 받는 순간 종이 정해지지만, 부화할 때까지 화면에는 보이지 않는다.
- 알은 파티의 한 칸을 차지한다(파티가 6마리면 받을 수 없다). 저장은 포켓몬 목록과 따로 `TrainerGame.egg`(선택 필드)에 둔다. 그래서 배틀·대표 펫·교환·PC·근처 대전 조건을 하나씩 고치지 않아도 알이 그 경로에 들어가지 않는다. 화면(파티 목록, 요약)만 알을 함께 그린다.
- 토큰은 라운지 회복 게이지(`countCenterHealTokens`)와 같은 자리에서 알에 쌓는다. 대표 펫 경험치·조우 게이지는 그대로 받는다.
- 부화는 패널을 열 때 진화처럼 장면을 보여 준다. 패널이 닫혀 있으면 펫 알림으로 알린다. 태어난 포켓몬은 Lv.1이고, 그 레벨까지의 레벨업 기술을 갖는다. 이로치 확률은 야생과 같다. 친밀도는 원작 부화 값 120이다. 부화 뒤 이름 짓기 질문은 포획 때와 같은 `nicknameOfferID`를 쓴다.
- 알 요약에는 원작 알 메모(남은 주기에 따라 4단계 문구)를 쓴다.
- 안농은 준희귀 무게 40(니로우와 같음)으로 배지 3개부터 나온다. 만날 때 절반은 아직 모으지 않은 모습 가운데서 고른다(명세 결정 15). `!`와 `?`는 A~Z 26개를 모은 뒤 후보에 들어간다.
- 안농 모습은 개체의 선택 필드 `unownForm`, 모은 기록은 세이브의 `unownForms`(놓아주거나 교환해도 남음)다. 교환은 2세대를 아는 상대에게만 하므로 모습 필드를 메시지에 함께 보내고, 받는 쪽은 `PokemonLegality`로 모습 값을 검사한다.
- 낮과 밤: 이브이와 같은 밤(20~4시, Mac 현지). 밤에는 부우부·니로우 무게 ×2, 레디바 ×½. 낮에는 반대다. 등급 확률은 바꾸지 않고, 같은 등급 안의 비율만 바뀐다.

## Task 1: 알 규칙

**Files:** `Domain/Sources/TrainerGame+Egg.swift`(새 파일), `TrainerGame.swift`, `TrainerGame+Codec.swift`, `TradeExchange.swift`, `LocalGameSaveStore.swift` · Test: `JohtoEggTests`

- [x] Step 1: 원작 부화 주기와 알 메모 문구의 출처를 확인해 적는다
- [x] Step 2: 실패하는 테스트. 받는 조건(배지 3개, 알 없음, 파티 6마리 미만), 종 8개 균등, 토큰으로 진행, 부화 결과(Lv.1, 기술, 친밀도 120, 도감 등록, 이름 짓기 질문), 부화 뒤 바로 다시 받기, 저장·옛 세이브 읽기, 알이 배틀·대표·교환에 들어가지 않음
- [x] Step 3: 구현과 통과

## Task 2: 알 화면

**Files:** 라운지(`LoungeField.swift`의 새 `LoungeService`, `HGSSLoungeView.swift` 대사), 파티 목록, `PartyPokemonSummaryView.swift`, 새 `HGSSEggHatchScene.swift`, 펫 알림 · Test: 화면 측정 테스트, 부화 장면 프레임 테스트

- [x] Step 1: 목업 승인(이 계획의 목업 1~3)
- [x] Step 2: 측정 테스트를 먼저 쓰고 구현. 부화 장면은 `HGSSEggHatchTimeline.json`의 프레임(0~24 정지, 25·38 1px 떨림, 56·82·113 효과, 128~144 흰 화면, 145~186 등장, 187 울음과 메시지)을 그대로 따른다
- [x] Step 3: `make ui-check`, `ui-qa` 검수, `make macos-audit-en`

## Task 3: 안농 규칙

**Files:** `local-encounters-v1.json`, `TrainerGame+LocalEncounter.swift`, `GamePokemon.swift`, `TrainerGame+Codec.swift`, `TradeExchange.swift`, `PokemonLegality` · Test: `JohtoUnownTests`, 기존 출현 상한 테스트

- [x] Step 1: 실패하는 테스트. 배지 3개부터 준희귀, 모습 고르기(절반은 안 모은 모습, `!`·`?`는 26개 뒤), 모은 기록, 교환 뒤 모습 유지와 잘못된 모습 거절, 초희귀 상한 유지
- [x] Step 2: 구현과 통과, 출현율 표(QA 기록) 갱신

## Task 4: 안농 화면

**Files:** 모습을 받는 그림 함수(`HGSSPokemonEntry.swift`, `PetView+DesktopPet.swift`, `PetView.swift` `menuIconView`, `ShinyPetSprite.swift`, 배틀 후면·필드 동행), `PartyPokemonSummaryView.swift` · Test: 모습별 그림 선택, 요약 측정 테스트

- [x] Step 1: 목업 승인(목업 4)
- [x] Step 2: 측정 테스트를 먼저 쓰고 구현. 모든 그림 경로가 `201-<모습>` 그림을 쓴다. 안농 요약에 모은 모습 28칸을 보여 준다
- [x] Step 3: `make ui-check`, `ui-qa` 검수, `make macos-audit-en`(2026-12-19. `ui-qa` 지적인 격자 가운데·아이콘 가운데·남은 설명 칸·글자 대비를 고치고 `JohtoUnownScreenTests`에 측정을 더함)

## Task 5: 낮과 밤

**Files:** `TrainerGame+LocalEncounter.swift`(`localEncounterSpecies`, `localDrawShares`, `localWildEvolution`, `johtoFieldEncounterBias`) · Test: `JohtoEncounterTests`

- [x] Step 1: 실패하는 테스트. 밤·낮 무게, 같은 등급 안에서만 비율이 바뀜, 낮·밤 모두 초희귀 상한 유지(편향 표를 낮·밤 두 벌로 검사)
- [x] Step 2: 구현과 통과, 출현율 표에 낮·밤 열 추가

## Task 6: 실제 앱 확인

- [x] Step 1: 격리 홈 세이브로 알 받기 → 토큰으로 부화 → 부화 장면·이름 짓기 → 저장, 안농 만남과 모은 기록, 밤 시간의 출현을 확인해 `docs/qa/`에 기록. 2026-12-19 일부 확인: 알 메모·부화 장면·이름 짓기·저장, 안농 모습 기록([기록](../qa/2026-12-19-johto-stage6-real-app.md)). 부화가 시작되지 않던 결함을 고쳤다. 라운지에서 알 받기, 토큰으로 자라기, 밤 출현은 실제 앱에서 보지 못함. 2026-12-19 7단계 후보 빌드로 라운지에서 걸어가 알 받기, 토큰으로 자라기, 메인 메뉴 위 부화를 확인([7단계 기록](../qa/2026-12-19-johto-stage7-release-candidate.md)). 밤 출현(낮에 확인)과 부화 시스템 알림(QA 앱 알림 권한 없음)은 보지 못했다

## 목업

스크래치패드의 합성 목업이다. 앱 그림과 Galmuri 글꼴로 만들었고, 구현 뒤 실제 렌더로 다시 확인한다.

1. 라운지에서 알 받기(`mock1-lounge-egg.png`): 키우미집 할아버지 모습의 직원이 예/아니요로 묻는다. 그림은 `lounge-actor-gsoldman1`인데 1층 손님(`centerBox`)이 같은 그림을 써서, 구현에서는 다른 시트나 다른 층을 고른다.
2. 파티의 알(`mock2a-party-egg.png`): 알 아이콘과 "알"만 쓰고 레벨·HP·성별은 비운다(원작과 같음).
3. 알 요약(`mock2b-summary-egg.png`): 능력 대신 알 메모 한 장. 문구는 자리표시이고, 구현에서 원작 문구로 바꾼다.
4. 부화 장면(`mock3-hatch.png`): 타임라인 프레임 0, 56, 113, 145, 187. 배경은 지금 보고 있는 화면이다.
5. 안농 요약(`mock4-unown-forms.png`): "모은 모습" 페이지에 7×4칸. 모은 모습은 아이콘, 못 모은 것은 글자, `!`·`?`는 A~Z 전에는 점으로 가린다.
