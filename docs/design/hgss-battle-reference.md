# HGSS 배틀 UI 조사와 구현 기준

조사일: 2026-11-05. 구현 기준: [배틀 재현 스펙](../specs/2026-11-05-hgss-battle-reproduction.md).

## 원작 근거

1. [Nintendo SoulSilver 공식 설명서](https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_SoulSilver), 인쇄 11–12쪽 / PDF 7쪽. 실제 상단·하단 화면과 HP·EXP·명령 설명을 함께 확인했다. HG와 SS의 동일 세대 인터페이스 기준으로 사용했다.
2. [pret/pokeheartgold HP bar 구현](https://github.com/pret/pokeheartgold/blob/master/src/battle/battle_hp_bar.c). single player/enemy 구분, HP·EXP 그리기, 최고 레벨의 빈 EXP 바를 확인했다. 참고 코드의 게임 UI 좌표와 실제 rendered tile의 원점은 구분한다.
3. [원작 기술 메시지/애니메이션 호출 순서](https://github.com/pret/pokeheartgold/blob/master/files/battledata/script/subscript/subscript_0001_UseMove.s). 기술 메시지와 연출을 묶는 순서를 참고했으며 원작 실행 코드나 ROM 효과 atlas를 이식한 것은 아니다.
4. [PokeAPI/sprites 분류](https://github.com/PokeAPI/sprites/blob/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/README.md). 고정 revision의 HGSS 정면·뒷면 및 animated-front 원본을 사용한다. 실제 animated 포맷은 GIF가 아닌 multi-frame APNG다.
5. [The Spriters Resource HGSS 분류](https://www.spriters-resource.com/ds_dsi/pokemonheartgoldsoulsilver/). HP Bars·Battle Bases·Text Boxes 자료의 분류를 보조 조사했다. 게시물을 재배포 허가로 해석하거나 sheet를 제품에 그대로 복사하지 않았다.

공식 설명서 원본은 외부 링크로 남기며 제품 리소스에 포함하지 않는다. UI 테두리·배경·명령 버튼은 SwiftUI Canvas와 픽셀 좌표로 재구성한다.

## 원작 화면의 역할

| 화면 | 구성 |
| --- | --- |
| 상단 256×192 | 왼쪽 위 상대 상태창, 오른쪽 위 상대 정면, 왼쪽 아래 아군 뒷모습, 오른쪽 아래 아군 상태창, 하단 대사창 |
| 상대 상태 | 이름·레벨·HP 바. 아군처럼 현재/최대 HP 숫자를 표시하지 않음 |
| 아군 상태 | 이름·레벨·HP 바·현재/최대 HP·파란 EXP 바 |
| 하단 256×192 | 파티 볼 줄, 큰 빨간 FIGHT, 아래 BAG/ RUN/ POKÉMON 세 명령 |
| 기술 화면 | 타입색 2×2 기술, PP·타입 정보, 취소 |

한국어 이름·버튼과 Galmuri 글꼴은 로컬라이징 대체다. 성별은 현재 게임 데이터에 없으므로 임의 아이콘을 만들지 않는다. HP 색은 50% 이하 노랑·20% 이하 빨강으로 표현한다. 최고 레벨 EXP는 원작 HP-bar 코드처럼 비운다.

## 제품에 적용한 좌표

`HGSSBattleLayout`의 내부 좌표는 DS 1px당 2pt다. 이는 reference-guided 재구성 좌표이며 ROM tile의 정확한 추출값이라고 주장하지 않는다.

| 영역 | 내부 pt 좌표 |
| --- | --- |
| 상단 화면 | 512×384 |
| 전장 / 대사 | y=0…288 / y=288…384 |
| 상대 HUD | x=0, y=40, 256×64 |
| 아군 HUD | x=256, y=192, 256×96 |
| 아군 / 상대 정면 효과 기준 | (128,220) / (384,120) |
| 하단 화면 | 512×384, 상단 바로 아래 |

배틀 셸은 공간이 충분하면 내부 좌표 1배(DS 2배), 부족하면 내부 좌표 0.5배(DS 1배)만 사용한다.
각각 외곽 포함 532×816pt / 266×408pt다. 화면 사이의 별도 장식·탭을 늘리지 않는다.
일반 메뉴는 기존 compact 셸을 유지한다. 배틀 가방·회복 대상 선택도 하단 화면에서 표시한다.

## 리소스와 연출

관동 151종에 대해 static front 151개·static back 151개·animated front APNG 151개, 총 453개를 오프라인으로 제공한다.
총 원본 크기는 3,074,281바이트다. 정적 이미지는 80×80, APNG canvas는 80…134px, 프레임은 13…58개다.
원본 프레임 크기와 지연 시간을 보존하며 60Hz tick에서 선택한다. 뒷모습은 정면을 뒤집어 대체하지 않는다.
APNG의 넓은 canvas는 정수 배율로 그리고 전장 경계에서 clip한다. 디코딩된 시퀀스 캐시는 최대 16개다.

`python3 scripts/import-hgss-battle-sprites.py`는 네트워크 없이 453개 파일의 SHA-256·CRC·canvas/frame 경계를 검사한다.
manifest와 권리 고지는 [리소스 출처](../../apps/macos/Projects/App/Resources/ASSET_SOURCES.md), [제3자 고지](../../THIRD_PARTY_NOTICES.md)에 남긴다.

배틀 시작은 원작 `subscript_0000_StartEncounter` 순서를 따른다: 상대 포켓몬은 제자리에서 어둡게 나타나 밝아지고 주인공 뒷모습(원본 `a/0/0/6` 셀)도 제자리에 서 있으며, "나타났다!" 뒤 "가랏!"과 함께 던지기·볼 포물선·볼 색 확대로 아군을 꺼낸다. 수치와 근거는 [배틀 시작 트레이너·볼 던지기](../specs/2026-11-23-hgss-battle-intro-trainer-send-out.md)에 있다. 관장전은 오버레이 115 컷인, 관장 정면 그림(`a/0/5/8`) 등장, 파티 게이지, 제자리에서 열리는 상대 볼 순서이며 [관장전 시작](../specs/2026-11-23-hgss-gym-leader-battle-start.md)에 정리했다.
야생전은 상대가 밝아지는 즉시 HP 바가 들어오며 시작 34틱(약 0.57초)에 출현 문구를 표시한다. 야생 출현·관장 도전 문구는 확인 키나 화면 클릭으로 최대 1초의 대기를 줄일 수 있다. 관장 등장 동작과 파티 게이지가 진행 중이면 이를 마친 뒤 출전한다.
야생전과 관장전 모두 볼에서 나온 포켓몬이 원래 색으로 돌아오면 HP 바가 들어온다. 첫 명령은 아군 HP 바와 종별 등장 모션이 모두 끝난 뒤 열린다.

HUD 진입, 원본 정면 APNG, 공격 준비/이동/피격 점멸/HP 감소,
기절 하강·포획 볼 이동과 실제 서버 흔들림 횟수를 표시한다. Reduce Motion은 이동·점멸과 sprite tick 진행을 제거한다.
같은 상대 입장과 같은 receipt는 다시 실행하지 않으며 숨김·절전·화면 이동 시 취소한다.

기술 연출은 현재 catalog의 **22개 이름 매핑·9개 프로필**을 사용한다. 원본 HGSS의 467개 기술별 스크립트·효과 atlas·사운드 전부를 재현한 것은 아니다.
등록되지 않은 기술은 내부 식별자를 유지하고 범용 피격 연출을 사용하며, 한국어 화면에는 `알 수 없는 기술`로 표시한다. 이 범위를 원본과 frame-for-frame 동일하다고 표현하지 않는다.

### 턴 끝 잔여 효과

씨뿌리기·독·화상·조이기류·뿌리박기·아쿠아링·저주·악몽은 효과마다 한 페이지로 재생한다. 원작 subscript 순서(메시지 먼저/애니메이션 먼저/씨뿌리기는 HP 두 개를 바꾼 뒤 메시지)와 archive61 공통 애니메이션 ID, 깜빡임 없는 HP 변화(`BATTLE_STATUS_NO_BLINK`)를 따른다. 효과별 표와 근거는 [턴 끝 잔여 효과 연출](../specs/2026-11-18-hgss-residual-effect-animation.md)에 있다. 날씨 특성 회복(건조피부의 비 회복)도 깜빡임 없이 HP를 올린 뒤 메시지를 보여 준다(`LocalBattleWeatherFeedback.Phase.heal`). 구현은 `LocalBattleResidualFeedback`과 `LocalResidualTimeline`이고, 공통 애니메이션은 `scripts/export-hgss-confusion.py`로 추출한다.

## 야생전·PvP 및 게임 규칙의 경계

- 실제 macOS 생산 경로는 야생전이다. 기존 서버 명령·다기기 권한·receipt가 판정한 결과만 표시한다.
- `HGSSBattleMode.link`는 공통 화면 및 offscreen fixture 표현이다. PvP 매칭·초대·턴 동기화 UI는 연결돼 있지 않다. 통신 화면 fixture를 실제 PvP 서비스로 소개하지 않는다.
- 원작은 전투 후 EXP를 얻지만 이 프로젝트의 성장은 토큰 기반이다. EXP 바는 현재 서버 진행 값을 표시하며, 이 UI 작업에서 전투 승리 경험치나 포획 확률을 새로 만들지 않는다.
- 배틀 중 포켓몬 버튼은 현재 지원하는 정보 화면이다. 교대를 구현했다고 표시하지 않는다. 활성화된 야생전의 도주는 실제 서버 명령을 사용하고 레거시 경로는 비활성 사유를 안내한다.

## 검증 산출물

기술 표시 이름은 `MoveDisplayName`이 HGSS 467개 ID·영문 이름·일부 이전 영문 표기로부터 한국어를 조회한다. 출처는 기존 데이터와 동일한 [고정 move_names.csv](https://github.com/PokeAPI/pokeapi/blob/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv/move_names.csv)다. `displayName`이 없는 이전 세이브와 PP 회복·배틀 메시지도 이 조회를 사용하며 내부 영문 식별자는 바꾸지 않는다.

기술 연출 예시는 HGSS 레벨업 자료로 검사한다: 불꽃세례 파이리 Lv7, 물대포 꼬부기 Lv13, 10만볼트 피카츄 Lv26, 덩굴채찍 이상해씨 Lv9, 냉동빔 라프라스 Lv32, 사이코키네시스 윤겔라 Lv40. 날개치기는 리자몽 Lv36, 화염방사를 포함한 전체 배틀 예시는 리자몽 Lv42를 사용한다. 불가능한 조합은 공통 fixture 생성기에서 거부한다.

`HGSSBattleReproductionTests`가 생성하는 `docs/generated/hgss-audit/`의 `hgss-battle-main.png`,
`hgss-battle-moves.png`, `hgss-battle-compact-panel.png`, `hgss-battle-reproduction.gif`를 실제 생산 컴포넌트로 렌더링한다.
`hgss-link-fixture.png`는 미연결 PvP 표시 fixture다. 생성물은 로컬 검토용이며 앱 실행·네트워크 대전 검증을 의미하지 않는다.

### 그린·레드전

그린은 상록체육관 실내에서 관장 VS 컷인과 본인의 정면 동작을 재생한다. 레드는 은빛산 눈 배경에서 중앙 볼 문양과 무작위 32×32 DS 픽셀 타일 전환을 거쳐 등장한다. 필드 맵이 없는 앱에서는 전환 아래에 해당 전투 배경을 표시한다. 레드의 배경색은 전투 시작 시각의 오전·낮(04–16시), 저녁(17–19시), 밤(20–03시)을 따르며 저장된 전투에서도 유지한다. 기술 연출 중 배경에 스크롤·팔레트 효과를 적용할 때도 같은 장소를 사용한다. 레드의 선두 등장 후 싸라기눈 공통 애니메이션 20을 먼저 보여 주고 시작 대사를 표시한다. [원본과 검증 범위](../specs/2026-11-24-green-red-trainer-battles.md).
