# 배틀 교체: 원작 "포켓몬 고르기" 화면 흐름

상태: 구현·검증 완료 (2026-11-20, 사용자 요청 "흐름 바꿔서 진행")

## 원작 근거

하트골드 `files/pbr/b_plist_gra.narc`는 pokeplatinum `b_plist_gra`와 바이트가 같다. 흐름은 pokeplatinum `src/battle_sub_menus/battle_party.c`의 `BattlePartyTask_SelectPokemonScreen`, `CheckCanSwitchPokemon`, `BattlePartyTask_DisplayCantSwitchMessage`, 배치는 `battle_party_text.c`(`sSelectPokemonScreenWindowTemplates`), `battle_party_sprites.c`(포켓몬 아이콘 128,72, `sSelectPokemonScreenCursorPositions`)를 따른다.

## 동작

- 배틀 교체 화면(포켓몬 버튼, 기절 뒤 강제 교체)에서는 기절한 포켓몬, 나와 있는 포켓몬까지 모든 칸을 고를 수 있다.
- 고르면 원작 고르기 화면(화면 18+19)을 연다. 큰 초록 버튼에 포켓몬 아이콘·이름·성별과 "교체한다", 아래에 "능력치를 본다", "기술을 본다", 돌아가기 버튼이 있다. 커서는 원작 꼭짓점 커서이며, 교체한다에서 아래로 가면 직전에 있던 아래 버튼으로 간다.
- "교체한다": 기절했으면 "{이름}는 싸우기 위한 기력이 남아있지 않습니다!"(77), 나와 있으면 "{이름}는 이미 배틀에 나가 있습니다"(76)를 아래 메시지 상자에 띄운다. 안내창은 하단 버튼 줄 전체를 덮고 긴 문구는 두 줄까지 표시한다. 기절 검사가 먼저다. 다음 입력(Enter·Esc·클릭)에 메시지를 닫고 같은 화면에 남는다. 교체할 수 있으면 바로 교체한다.
- 2026-12-15 사용자 녹화(닥트리오의 개미지옥 앞 코뿌리). 로컬·통신대전에서 나와 있는 포켓몬이 묶여 있으면(묶기류·뿌리박기·검은눈빛·그림자밟기·자력·개미지옥, `TrainerGame.playerSwitchTrapped`) "교체한다"에 "{나와 있는 포켓몬}를 돌아오게 할 수 없습니다!"(78)를 같은 방식으로 띄운다. 검사 순서는 77 → 76 → 78이고 78의 이름은 화면을 열 때의 0번 칸, 곧 나와 있는 포켓몬이다(하트골드 `asm/overlay_08.s` 0x4d → 0x4c → 0x4f → 0x5d → 0x4e, pokeplatinum `CheckCanSwitchPokemon`; 묶임 값은 하트골드 `BattlerCanSwitch`가 파티 화면에 넘긴다). 강제 교체(기절·바톤터치)에는 띄우지 않는다. 온라인 배틀은 서버가 판정한다. 전에는 교체 명령이 조용히 거절되고 그 안내가 메뉴 전환과 함께 지워져, 명령 화면으로만 돌아갔다.
- "능력치를 본다"는 요약의 능력 페이지, "기술을 본다"는 기술 페이지를 연다. 돌아가기는 고르기 화면으로 온다.
- 돌아가기·Esc는 파티 칸 선택으로 돌아간다.
- 2026-11-27 사용자 요청. 자발 교대의 파티 목록에서 Esc는 취소 버튼과 같이 배틀 명령으로 돌아간다. 강제 교대나 명령 처리 중에는 목록에 머문다. 두 경우 모두 패널을 열어 두고 배틀 행동을 실행하지 않는다.
- 같은 근거로 교체 화면의 물음은 "포켓몬을 선택해 주십시오"(6) 하나다([PP 도구 명세](2026-11-20-pp-item-move-selection.md)).

## 한국어 문구

하트골드 한국어판 ROM 문구는 확보하지 못했다. 한국어판 플라티나 ROM 문구를 따른다. 근거는 [ksiwon/radiant-platinum](https://github.com/ksiwon/radiant-platinum) `01888ce`의 `docs/PARITY.md` §2.26(76·77)과 `src/ui/battle/romText.ts`(15 "교체한다", 18 "능력치를 본다", 19 "기술을 본다")다. 76·77은 그 문서의 인용(이름 자리 ○○)이고 ROM 줄을 직접 비교하지는 않았다. 78은 PokemonWorkshop/PSDKTechnicalDemo `Data/Text/Dialogs/100020.csv` 37행의 공식 한국어 번역 "[이름][을/를] 돌아오게 할 수 없습니다!"를 따른다(일본어 「をもどすことが できない!」). 같은 파일의 77행이 "남아 있지"로 띄어 써 플라티나보다 뒤 세대 문구로 보이며, 플라티나 ROM 줄과 직접 비교하지는 않았다. 영어는 원작 msg_0006_00078 "{name} can’t be switched out!"이다. 영어는 원작 영어(SHIFT, SUMMARY, CHECK MOVES)다.

## 원작과 다른 점

- 파티 칸 목록은 원작 배틀 파티 버튼 그림이 아니라 기존 필드식 칸을 쓴다.
- "능력치를 본다"·"기술을 본다"는 원작 배틀 전용 요약 화면 대신 앱의 요약 화면(능력, 싸울 기술 페이지)을 연다. 요약 화면의 회복 버튼은 배틀 가방으로 간다(강제 교체 중에는 아무 동작도 하지 않는다).
- 원작 효과음은 재생하지 않는다.

## 검증

- `HGSSVisualAuditTests`: `battleSelectPokemonScreenUsesTheBattlePartyArtwork`(일반·"이미 나가 있음" 렌더), `battleSelectPokemonCursorFollowsTheOriginalStops`, `battleSelectPokemonRefusesFaintedAndActivePokemon`. 구현 전 컴파일 실패(RED), 구현 후 통과.
- `GymBattlePresentationTests.healthyBatonPassReplacementDoesNotClaimTheActorFainted`: 물음 문구를 원작 기준으로 바꿔 실패 확인 후 통과.
- PetPresentation 전체 571개 통과.
- 2026-12-15 묶임 거절: `LocalSwitchPlaybackTests.trappedActivePokemonBlocksOnlyVoluntarySwitch`(구현 전 컴파일 실패 → 통과), `battleSelectPokemonRefusesFaintedAndActivePokemon`에 78과 검사 순서 추가(구현 전 컴파일 실패 → 통과). 실제 앱 확인 남음.
