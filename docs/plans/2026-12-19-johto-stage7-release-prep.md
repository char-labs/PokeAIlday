# 성도 7단계: 배포 준비

- 날짜: 2026-12-19
- 명세: [2세대(성도) 확장](../specs/2026-12-17-johto-generation.md) "작업 순서" 7(배포 준비: 이전 버전 세이브로 업데이트, 새 버전끼리 교환·대전, 릴리스 검증)
- 상태: 승인됨(2026-12-19), Task 1~4 완료. 커밋·DMG·공개 전

## 시작 전 답 (2026-12-19)

1. 버전은 0.4.0이다.
2. 범위는 "준비만"이다. 성도를 켜고, 업데이트 문구를 넣고, 남은 실제 앱 확인까지 한다. DMG 빌드, `make macos-release-verify`, 서명·공증, 설치·업데이트 매트릭스, 업로드·피드·태그·릴리스는 이 단계에 넣지 않는다. 사용자가 따로 승인하면 [앱 업데이트 문서](../operations/app-updates.md)의 릴리스 순서로 진행한다.
3. 4단계·6단계에서 실제 앱으로 보지 못한 항목을 성도를 켠 Release 설정 빌드로 함께 확인한다. 4단계의 "성도를 끈 Release에서 기존 세이브" 항목은 성도를 켜면 해당하지 않으므로, 0.3.17 세이브를 0.4.0으로 여는 확인으로 대신한다.
4. 앱의 새로워진 점과 라운지 TV 소식은 아래 초안을 승인받은 뒤 넣는다. 새로워진 점 첫째·셋째 줄은 2026-12-19 사용자가 고친 문구다.

## Task 1: 성도 켜기

- [x] Step 1: `JohtoRelease.isEnabled`를 빌드 설정과 관계없이 `true`로 둔다. 함수 인자 `johto:`의 기본값으로 쓰이므로 열거형은 남긴다. 테스트가 이미 `johto: false`로 관동만의 동작을 따로 확인한다.
- [x] Step 2: Release 설정 빌드(소유자 키)가 성공하고, 빌드한 앱의 `--verify-battle-catalogs`가 성도 출현표·종·성장표까지 통과하는지 확인한다.

## Task 2: 0.4.0 문구

- [x] Step 1: `MARKETING_VERSION` 0.4.0, `CURRENT_PROJECT_VERSION` 55.
- [x] Step 2: 승인받은 새로워진 점(`AppVersionNotice`)과 라운지 TV 소식(`newsByVersion`), 영어(`localization-en.json`), 웹 `updates.json` 맨 앞 항목. 웹 항목의 날짜는 공개하는 날로 다시 맞춘다.
- [x] Step 3: `AppVersionNoticeTests`, `LocalizationTests`, `python3 scripts/release-preflight.py`, 라운지 TV 화면 렌더(한국어·영어 넘침).

## Task 3: 실제 앱 확인 (Release 설정, 격리 홈)

설치본과 겹치지 않게 앱을 임시 폴더에 복사해 번들 ID를 바꿔 띄운다(`pokeailday-app-qa`). 클릭 전에 사용자에게 묻는다.

- [x] Step 1: 이전 버전에서 업데이트. 0.3.17 앱(공개 DMG 대신 `v0.3.17` 태그를 분석 토큰 없이 빌드)을 같은 QA 번들 ID로 띄워 모험(배지·포켓몬·PC)을 저장한 뒤 0.4.0 빌드로 연다. 기대: 트레이너·포켓몬·배지·돈이 그대로이고, 새로워진 점 0.4.0과 라운지 TV 소식이 나온다.
- [x] Step 2: 4단계 남은 것. 배지 3개 세이브의 야생 출현에 성도 종이 섞이는지, 배지 8개 세이브에서 배회 전설이 나오는지(세이브에 배회 상태를 넣어 확인), 레드 보상이 메인 메뉴에서 바로 뜨는지.
- [x] Step 3: 6단계 남은 것. 라운지에서 할아버지에게 걸어가 알 받기, 토큰으로 알이 자라 부화 알림이 뜨는지(격리 홈에 트랜스크립트 링크), 밤 시간의 출현. 밤 출현은 Mac 시각이 20시~3시일 때만 볼 수 있어 그 시간에 확인하거나 보지 못함으로 남긴다.
- [x] Step 4: 두 앱 교환·대전. 0.4.0 두 앱끼리 성도 포켓몬(알에서 태어난 포켓몬, 안농 포함) 교환과 근처 대전 한 판. 0.3.17 앱과 0.4.0 앱 사이에서는 관동 포켓몬 교환은 되고 성도 포켓몬은 "상대가 업데이트해야 한다"고 막히는지.
- [x] Step 5: 되돌림. 성도 데이터가 든 세이브를 0.3.17 앱으로 열면 원본을 보존하고 안내하는지.

결과: [0.4.0 후보 실제 앱 확인](../qa/2026-12-19-johto-stage7-release-candidate.md). 부화 시스템 알림, 배회 전설, 밤 출현, 라운지 TV 화면은 실제 앱으로 보지 못했고 테스트와 렌더로 확인했다.

## Task 4: 검사와 기록

- [x] Step 1: `make macos-test`, `make ui-check`, `make macos-audit-en`. 2026-12-19 처음 실행에서 두 건이 실패했다. `EnglishBattleTextTests.wholeWildBattlesProduceNoHangul`은 최적화하지 않은 Debug 코드의 큰 프레임(`LocalCombat.attack` 약 82KB)이 512KB 테스트 스레드를 넘긴 것이라 테스트를 8MB 스택 스레드에서 돌게 고쳤다(Release는 같은 경로가 20KB 아래, 앱은 메인 스레드). `BattleLearningVisualTests.levelUpStatsUseTheOriginalWindowAndTheDialogueFace`는 한 번만 실패했고 단독 실행과 전체 실행 두 번에서 다시 나오지 않아 원인을 찾지 못했다. 고친 뒤 `make macos-test` 전체, `make ui-check`, `make macos-audit-en` 통과
- [x] Step 2: QA 기록(`docs/qa/`), 명세 상태, 4·6단계 계획의 남은 항목, `docs/plans/README.md`.

## 문구 초안

### 새로워진 점

| 한국어 | 영어 |
| --- | --- |
| 성도 지방이 열렸어요. 이제 총 251마리의 포켓몬을 만나고, 성도 체육관 8곳과 사천왕·목호에게 도전할 수 있어요. | Johto is open. You can now meet all 251 Pokémon and challenge the eight Johto Gyms, the Elite Four and Lance. |
| 새 모험은 관동과 성도 중에서 첫 포켓몬을 골라요. 라운지에서 받은 알은 AI 작업을 하는 동안 자라서 부화해요. | A new adventure starts with a partner from Kanto or Johto. An Egg from the Lounge grows and hatches while you work with AI. |
| 성도 포켓몬을 플레이어와 교환하려면 서로의 PC 모두 업데이트해 주세요. 설정 하단의 '업데이트 확인'에서 업데이트할 수 있어요. | To trade Johto Pokémon with another player, both of you need to update. Use Check for Updates at the bottom of Settings. |
| 게임 화면과 펫의 도트가 더 선명해졌어요. 게임 화면 크기는 선명하게 보이는 단계로 맞춰져요. (2026-12-20 추가, 사용자 승인) | The game screen and your pet look sharper. The game screen now resizes in steps that keep the pixels crisp. |

### 라운지 TV 소식

| 쪽 | 한국어 | 영어 |
| --- | --- | --- |
| 1 | 관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다! | (기존 영어) |
| 2 | 큰 소식입니다! 성도 지방으로 가는\n길이 드디어 열렸대요! | Big news! The road to Johto\nis finally open! |
| 3 | 도라지시티의 비상 관장부터\n사천왕까지 도전자를 기다린대요! | From Falkner in Violet City\nto the Elite Four, they await you! |
| 4 | 짜잔! 라운지의 할아버지가\n포켓몬 알을 맡겨 준대요! | Ta-da! An old man in the Lounge\nwill let you have a Pokémon Egg! |
| 5 | 다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다! | (기존 영어) |

## 이 단계에 넣지 않은 것

- DMG 빌드와 `make macos-release-verify`, 설치·Sparkle 업데이트 매트릭스, 업로드·피드·태그·GitHub 릴리스. 공개는 사용자 승인 뒤 별도로 한다.
- 안농 완성 보상(결정 15에서 추후 논의).
