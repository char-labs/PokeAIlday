# 관장 상금·대화 검증 (2026-11-09)

Spec: [상금과 지급 대화](../specs/2026-11-09-hgss-gym-prize-money.md)

## 원문 대조

원본 고정 revision: [pret/pokeheartgold e1d5a46](https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd).

| 대상 | 원본 관찰 | 현재 적용/차이 |
| --- | --- | --- |
| CalcPrizeMoney | party[npoke-1].level ×4×prizeMoneyValue×분류 계수 | 기존 Red/Blue 파티 마지막 레벨, 싱글 기본 배율1 |
| sPrizeMoneyTbl | 관장/ELITE_FOUR_KOGA30, ROCKET_BOSS45, LEADER_BLUE40 | 독수는30·비주기는45. 도희/그린으로 교체하지 않음 |
| sub0004 BattleWin | 승리839→관장 패배 대사→PayPrizeMoney→33→별도 돈받기341→전투 종료 | 기존 승리/인정 대사 뒤 상금 페이지를 넣고 배지는 그 뒤에 표시 |
| msg0197/33 | 플레이어 이름, 돈 금액, 승리 상금 의미 | 이름 필드가 없어 `상금으로 {금액}원을 손에 넣었다!`; 한국어 영상의 지급 어휘 반영 |
| msg0197/1275 | 엄마 송금 추가 분기 | 앱에 저금 기능이 없어 도입하지 않음 |
| 한국판 발매본 | 한국어 관장전 영상 2건의 지급 첫 두 줄 직접 확인 | `상금으로` / `{금액}원을 손에 넣었다!` 확인. 이름/강제 줄바꿈 생략, 일반 msg33 전체 문자열은 미검증 |

지급 페이지는 원본의 `{name} got ${amount} for winning!` 의미와 치환 대상을 대조했다. 기존 관장 인정 대사는 각색본이며 이번 상금 변경에서 원작 발매 대사로 바꿨다고 주장하지 않는다. 원작의 음악/프레임/필드 이벤트 전부를 재현한 변경도 아니다.

고정된 원본 파일을 별도로 내려받아 식·8분류·순서를 assert 검증했다. 로컬 근거: `build/qa-gym-prize-source/manifest.json`.

| 파일 | SHA256 |
| --- | --- |
| src/battle/battle_command.c | 42d3626a67a1d8b7dadb18330b2a8872e2da26b5a50aa4f96af912cf6332ac8e |
| asm/overlay_12_battle_command.s | 4e9ae08563e7583973020aa1bb24d0629a74495e78d3ae3418d11b80a2744bb3 |
| files/battledata/script/subscript/subscript_0004_BattleWin.s | dd74a30b1eed2ea90f2958c479a686391d6cdb36e5d8403f78cdea94e20a5e8b |
| files/msgdata/msg/msg_0197.json | 3c0ef35af52eda4f307c2b4d0a70e29188a4f3c1a5bc46b8964899bd9fd365b3 |

## 실제 구현 검증

- 지급 전 회귀: 새 LocalGymPrizeTests에서 실제 최종 승리 후 돈/지급 문구 부재를 재현했다. 소지금 상한 회귀도 먼저 실패 확인했다.
- PetDomain 전체284 tests/54 suites 통과: 8명 실제 마지막 격파의 금액·배지·종료, 중간/중복/순서 위반/포기 미지급, 고양이돈받기 분리, 과거 배지 소급 없음, 상한 및 기존 패배/동시 전멸 처리 포함. `/tmp/pokeailday-gym-prize-domain-final.log`.
- GameSyncClientTests 전체23 tests/9 suites 통과: 실제 TokenUsageStore의 웅 승리4페이지와4680원, 명령/대화 중복, 재시작, 저장 실패 시 금액·배지·대화 미발행 및 복구 후1회 지급. `/tmp/pokeailday-gym-prize-runtime-final.log`.
- 대상 Presentation5 tests/2 suites 통과: 기존 관장 화면+8종 지급 페이지512×384 렌더. `build/ux-review/gym-prize/`의 웅1680원/비주기9000원 이미지를 직접 확인했고 메시지가 영역 안에 표시된다. `/tmp/pokeailday-gym-prize-presentation.log`.
- 초기 전체 Domain 실행의 과거 “상금 없음” 기대값 실패는 새 승인 규칙으로 갱신한 뒤 전체 재검증했다. 앱 런타임 새 fixture는 내부 도메인 API를 호출하지 않도록 수정 후 통과했다.
- 최종 Debug 앱 빌드 통과: `/tmp/pokeailday-gym-prize-app-build.log` (`/tmp/pokeailday-entry-app-derived/Build/Products/Debug/PokeAIlday.app`). `make layout-check`, 문서 내부 링크와 `git diff --check` 통과. 실 사용자 설치본은 교체하지 않았다.

## 경계

실제 설치본 교체·사용자 저장 변경·커밋·푸시·배포는 하지 않는다. 서버/Kotlin/API 계약 변경이 없어 API lint/test는 실행하지 않는다. 467기술 전체 렌더링을 다시 실행한 변경이 아니며 대상 도메인·앱/관장 표시 검증으로 구분한다. 일반 msg33의 한국판 전체 문자열·ROM 빌드 식별과 실제 두드리는 앱 UI의 전체 지급 과정은 별도 검증이 남아 있다.

## 한국어 지급 화면 재조사 (2026-11-09)

공략 본문을 원문으로 인용하지 않고 실제 게임 화면을 직접 읽었다. areviewer 공략 4편과 mirukr 공략 2편의 캡처 140장에는 지급 장면이 없었고, 공개 플레이 영상에서 다음 화면을 확보했다. OCR은 탐색 보조로만 사용하고 아래 프레임을 직접 확인했다.

| 직접 관찰한 화면 | 한국어 표시 | 앱 적용 |
| --- | --- | --- |
| [블루오션 GameCast 이향전 8:23](https://www.youtube.com/watch?v=QpTkFoKjAFY&t=503s), 2010-02-25 업로드 | `블루오션은 상금으로` / `4920원을 손에 넣었다!` | `상금으로 {금액}원을 손에 넣었다!` |
| [비상전 6:51](https://www.youtube.com/watch?v=ADo84ar4iFI&t=411s), 2017-06-04 업로드 | 플레이어 이름 뒤 `상금으로` / `1560원을 손에 넣었다!` | 같은 어휘와 구분자 없는 숫자 사용 |
| 두 영상의 다음 스크롤 | `어머니에게 약간 보냈다` | 저금 기능이 없어 추가하지 않음 |

기존 `받았다!`는 실제 지급 화면의 `손에 넣었다!`와 달랐으므로 8명 공통 지급 경로와 도메인/런타임/표시 테스트를 수정했다. 원작 첫 줄의 이름과 조사는 앱에 해당 필드가 없어 생략한다. 앱은 한 지급 페이지 안에서 자동 줄바꿈하며 원작의 이름 포함 두 줄 배치를 그대로 복제하지 않는다. 강제 개행은 현재 런타임에서 별도 대화 페이지로 해석되므로 추가하지 않았다.

두 사례 모두 어머니 송금 분기이며, 한국판 ROM/메시지 파일을 확보하거나 빌드를 식별한 검증은 아니다. 일반 msg33 전체 텍스트를 직접 확인했다고 주장하지 않으며, 확인한 지급 어휘와 앱 적용상의 차이를 구분한다. 관장별 인정 대사 원문 전체를 검증한 작업도 아니다.

재현용 근거는 ignored `build/qa-hgss-korean-prize/verified-frames.json`과 해당 프레임에 보관했다. 웹에서 본 게임 캡처·영상은 Git에 추가하지 않는다.

| 프레임 | SHA256 |
| --- | --- |
| claire-503.png | 0775f1b3e5d2febe10f5b76d9f04148bd7e43bbfdfc81e603b76abff661e0fa2 |
| claire-505.png | f6fdfbe7c7f51a70f7370f5bb5f26f9a724f4e9e21861dd60c33c67b6c09fdf8 |
| falkner-411.png | fdf6e81858467d20c14e11a2449e18dfbbf436759eab10ffb034aa8e03766e20 |
| falkner-412.png | 20b461222532ede33c3481039ae12f9743d44ac4da0a924f8dcd30fb2141814e |

문구 수정 후 재검증: PetDomain 대상13 tests/2 suites, GameSyncClientTests 대상10 tests/2 suites, PetPresentation 지급 렌더1 test/1 suite(8종 이미지) 통과. `/tmp/pokeailday-korean-prize-{domain,runtime,presentation}.log`. 비주기9000원 렌더를 직접 확인해 새 문구가 대화 영역에 들어감을 확인했다. `git diff --check` 통과. 이번 추가 검증은 대상 테스트 빌드이며 전체 앱 재빌드/설치 검증으로 확대해서 표시하지 않는다.
