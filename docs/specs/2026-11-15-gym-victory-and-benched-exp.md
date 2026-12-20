# Change spec: 관장전 승리 후 배지 연출과 벤치 포켓몬 경험치 표시

Status: Implemented; 교대 승리 시 벤치 경험치 실제 조작 확인 남음
Owner: char-yb
Approval: 2026-11-15 사용자 버그 제보. ① 관장에게 이긴 뒤 "다음 만남을 기다리고 있어요" 대기 화면이 나오는 대신 관장 선택이나 메뉴로 가고, 그 전에 배지를 얻었다는 연출을 보여 줄 것(원작과 같을 필요는 없음). ② 교대해서 이긴 배틀에서 원작처럼 필드에 없는 포켓몬의 경험치 창이 보이지 않을 것.
Current contract: [로컬 싱글플레이 · 배틀 경험치](../domain/local-single-player.md#배틀-경험치와-능력-변화-피드백), [배지 케이스 표시](../domain/local-single-player.md#배지-케이스-표시-2026-11-09), [macOS 조작](../guides/macos-controls.md)

## Change and acceptance

원작 근거는 pret/pokeheartgold(커밋 `4e95633`)이다.

- **배지 연출**: 관장전 배틀 대화가 끝나면 대기 화면 대신 배지 획득 화면이 한 번 나온다. 위 화면은 남색 배경에서 배지가 작게 나타나 커지며 내려앉고, 착지 순간 흰 플래시, 이후 흰 빛줄기와 반짝임이 이어진다. 대화창은 원작 문구 구조("{PLAYER} received the Zephyr Badge from Falkner!", `scr_seq_0859_T22GYM0101.s`)를 따라 "{관장}에게서 {배지}을(를) 받았다!"와 "관동 배지 N/8"을 보여 준다. 원작은 이 순간 배지 그래픽 없이 문구와 팡파르(`SEQ_ME_BADGE`)만 쓰므로 연출은 이 앱의 디자인이다.
- 2026-12-20 사용자 요청("배지 획득 시 나오는 연출 및 애니메이션이 … 관동은 들어가있는데 성도는 안들어가있는듯"): 성도 체육관의 첫 승리도 같은 배지 획득 화면을 띄운다. 그림은 그 성도 배지, 둘째 줄은 "성도 배지 N/8"이다. 재대결은 배지가 늘지 않으므로 나오지 않는다(관동과 같다).
- 아래 화면은 배틀 명령 화면과 같은 모양으로 **관장 선택**(큰 버튼, Enter)과 **메뉴**(Esc)를 둔다. 관장 선택은 배지 케이스(다음 관장 도전 화면)로 간다. ←/→로 두 버튼 사이를 움직인다. 움직임 감소 설정에서는 연출 없이 마지막 모습만 보인다. 다른 화면으로 나가면 다시 나오지 않는다.
- **벤치 포켓몬 경험치**: 원작 `Task_GetExp`는 경험치를 받는 포켓몬이 필드에 있을 때만 EXP 바를 움직인다(`battle_command.c`의 `slot == selectedMonIndex[expBattler]`). 필드에 없는 참여 포켓몬은 "{이름}은(는) N의 경험치를 얻었다!" 문구만 나오고, 상태 창은 필드 포켓몬 그대로이며 바와 레벨이 바뀌지 않는다. 처리 순서는 원작처럼 파티 순서다.
- 벤치 포켓몬이 레벨업하면 문구와 능력치 창(증가량 → 현재값)은 그대로 나오고, 원작처럼 창 위에 그 포켓몬의 아이콘·이름·레벨 명판을 붙인다(`BattleSystem_LoadLevelUpNameplate`). 기술 습득도 그대로 진행한다.

Non-goals: 원작 팡파르·효과음(오디오 보류 정책), 관장의 필드 대사와 기술머신 지급, 배지 광택 닦기.

## Constraints and open decisions

- 배지 지급·상금·저장 규칙은 바꾸지 않는다. 표시만 바꾼다.
- 배지 획득 화면은 저장된 배지 수가 늘어난 순간을 보고 띄운다. 앱을 다시 열면 다시 나오지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `GymBattlePresentationTests.badgeAwardLandsTheBadgeThenOffersGymLeadersAndMenu`(타임라인과 4개 프레임 렌더링, `docs/generated/hgss-audit/badge-award-*.png`), `BattleExperienceExitTests`(벤치 포켓몬은 문구만·HUD 유지, 필드 포켓몬은 바 애니메이션, 벤치 레벨업 페이지는 HUD 레벨을 바꾸지 않음).
- Verification scope/date and skipped checks: 2026-11-15 PetPresentation 전체(교체 전 1건 실패를 의도대로 고친 뒤 대상 스위트 재실행), PetDomain 356개 통과. 실제 앱에서 관장 승리와 교대 승리를 직접 재현하지는 않았다.
- 2026-12-02 macOS Debug 격리 세이브에서 웅전 마지막 상대를 남기고 앱을 다시 열어 승리했다. 수정 전에는 기술머신 대화 뒤 야생 대기 화면이 열렸다. 수정 후 같은 조건에서 그레이배지 획득 화면(1/8)을 확인하고 Enter로 다음 관장 이슬을 확인했다. 배지 케이스에서 새로 도전해 꼬마돌과 롱스톤을 연속으로 쓰러뜨린 경우에도 배지 화면을 확인했다. 이 경로에서 화면이 열리자마자 Esc를 보낸 한 차례에는 야생 대기 화면이 보였다. 이어 하기에서 배지 화면이 열린 뒤 1초 후 Esc를 보냈을 때는 메인 메뉴가 열렸다. 같은 전환을 재현한 회귀 테스트는 수정 전에 실패했고 수정 후 관장전 화면 테스트 15개가 통과했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [로컬 싱글플레이](../domain/local-single-player.md), [macOS 조작](../guides/macos-controls.md). [2026-11-09 경험치 QA](../qa/2026-11-09-battle-experience-exit.md)의 "벤치 포켓몬 HUD 대체"는 이 스펙으로 대체된다.
- Unresolved follow-ups and their active destination: 교대 승리 시 벤치 경험치 실제 앱 조작 확인(이 스펙).
