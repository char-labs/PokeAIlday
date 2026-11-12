# HGSS 배틀 화면·연출 재현

Status: Approved — 사용자 2026-11-05 웹 조사 및 HGSS 배틀 디자인·애니메이션 재현 요청.

Verification: Verified — macOS 전체 99개 테스트, 앱 빌드, 리소스 453개 SHA-256/CRC/프레임 검사, layout/diff 검사 통과. 실제 앱 실행·온라인 PvP·ROM과의 frame-for-frame 비교는 수행하지 않았다. [웹 조사와 재현 범위](../design/hgss-battle-reference.md).

한국어 표시·합법 기술 fixture 후속 검증: `make macos-test` 112개 통과(Domain 48, TokenUsageTracking 11, Presentation 46, 현재 workspace의 AppUpdates 7), 앱 빌드·layout/diff 검사 통과. 467개 ID 전체·기존 학습 기술 전체·이전 영문 표기·영문 대사·불가능한 종/레벨 조합 거부를 확인했고 PNG/GIF를 다시 생성했다. 내부 기술 식별자는 변경하지 않았다.

## 현재와 목표

현재 야생전은 서버 명령과 연결돼 있으나 244pt 전장·44pt 대사·96pt 명령을 한 화면으로 축약한다. 아군도 정면 이미지를 사용하며 EXP창이 없다. PvP 서버 battle 기반은 있으나 macOS 매칭·PvP 플레이 경로는 없다. 이 작업은 PvP 서버 신규 구현으로 확대하지 않는다.

원작 256×192 논리 화면 두 개를 배틀에서만 수직으로 배치한다. 상단은 전장/대사, 하단은 명령이다. 다른 메뉴는 현행 단일 화면을 유지한다. 512×384pt 내부 좌표를 화면별로 사용하고 외부 셸은 DS 논리 좌표 1배/2배의 정수 배율만 쓴다. 공간이 충분하면 2배, 작은 화면에서는 1배로 표시하며 비정수 확대·축소와 전장 스크롤은 금지한다.

## 시각 기준

- 아군은 왼쪽 아래의 HGSS 뒷모습, 상대는 오른쪽 위의 HGSS 정면. 방향 없는 이미지로 아군 뒷모습을 대체하지 않는다. 누락 시 중립적인 픽셀 실루엣/이름을 사용한다.
- 상대 상태창은 왼쪽 위, 아군 상태창은 오른쪽 아래. 원작의 비대칭 각진 외곽선·크림색 판·진회색 그림자·픽셀 HP 배치를 재구성한다. 상대 HP 숫자는 숨기고 아군은 현재/최대 HP 및 파란 EXP 바를 표시한다. HP 녹색/노랑/빨강 임계값과 상태 표시를 공유한다. 미수집 성별은 임의로 만들지 않는다.
- 대사창은 상단 화면 아래 48 DS px 영역. 하단은 파티 볼 줄, 큰 빨간 싸운다, 아래 가방/도망/포켓몬 세 버튼. 기술 선택은 타입색 2×2 슬롯, PP 및 타입, 취소를 원작 질서로 배치한다.
- 모든 좌표·그리기·이미지 샘플링은 논리 픽셀 정수에 맞춘다. 한국어는 기존 Galmuri 대체 폰트를 사용한다. 원작 글꼴 비트맵·효과음·ROM 그래픽은 새로 추출하지 않는다.
- 기존 PokeAPI/sprites 고정 리비전의 HGSS 정면/뒷면/공개 animated-front 자료를 사용하고 출처·해시·범위를 기록한다. 팬 프로젝트의 기존 제3자 권리 경계를 유지한다.

## 모션

입장 슬라이드와 바운스, 공격 준비→기술 효과→피격 점멸→HP 감소→회복, 기절 하강·포획 볼 흔들기를 정수 좌표/프레임으로 재현한다. 서버 결과를 변경하지 않고 기존 receipt 기반 타임라인을 확장한다. 최초 화면 진입의 입장만 한 번 실행하며 같은 receipt·다기기 polling으로 재실행하지 않는다. Reduce Motion은 이동/점멸을 없애고 텍스트·HP 결과는 유지한다. 화면 이탈·앱 숨김·절전 시 중단하고 canonical 상태로 합류한다.

현재 지원 기술의 연출은 원작의 공간·순서를 기준으로 개선하지만, 467개 원본 기술 스크립트 및 ROM 전용 atlas를 모두 가져온 것처럼 주장하지 않는다. 실제 구현한 프로필과 없는 프로필의 범용 피격 fallback을 구분한다. 상대 도트의 공개 프레임이 있으면 이를 사용하고 없는 뒷면 프레임을 임의 생성하지 않는다.

## UX·연결

2026-11-05 추가 승인: 기술명은 화면 표시에서 한국어로 통일한다. HGSS 전체 467개 이름을 고정 PokeAPI 언어 3/9 자료로 조회하며 ID를 우선한다. 이전 세이브·영문 displayName·회복 대상·학습·대사도 공통 `MoveDisplayName`을 사용한다. 미등록 영문 기술을 임의 번역하지 않고 `알 수 없는 기술`로 표시하며 원본 ID·name·애니메이션 키는 보존한다.

연출 fixture도 종·레벨의 실제 HGSS 레벨업 목록을 확인해 생성한다. 이상해씨 냉동빔과 36레벨 리자몽 화염방사는 fixture 생성 단계에서 실패하며, 각각 32레벨 라프라스·42레벨 리자몽을 사용한다. 기술머신을 구현한 것으로 가정하지 않는다.

기존 방향키·Enter·1–4·Esc/B 동작과 서버 대기·에러·다른 Mac 이어받기를 동일 하단 화면 안에서 유지한다. 추가 관리 패널·상태 카드·장식 배지를 넣지 않는다. 대기 조우의 시작/도주도 하단 화면에 통합한다. 활성화된 서버 게임은 실제 지원하는 배틀 도주를 제공하고 레거시 경로는 비활성 사유를 표시한다. 포켓몬 선택이 전투 중 교대를 구현하지 않았다면 교대라고 오표시하지 않는다.

공통 렌더러에 wild/trainer/link 표현 모드를 두고 link에서는 포획/야생 표현을 하지 않는다. 실제 PvP 연결 버튼은 만들지 않고 fixture와 문서에만 미연결 상태를 명시한다.

## 수락 기준

- 실제 야생전 생산 경로에서 아군 HGSS 뒷모습과 상대 정면이 사용된다. 스타터·진화·포획 종을 포함한 관동 151종 리소스가 오프라인으로 제공된다.
- 상단/하단 각각 256×192 논리 좌표와 정수 배율, 내용 높이·패널 배치·작은 화면 fallback을 검증한다.
- HP 임계값, EXP(최대 레벨·진화 대기·레벨 경계 포함), 상태 및 긴 한국어 이름/기술·대사를 검증한다.
- 입장·공격·피격·HP·기절·포획·모션 감소·취소·중복 receipt를 검사한다.
- 야생 기본/기술/피격/기절/포획/다른 기기/연결 PvP fixture를 offscreen PNG 및 GIF로 출력해 최대 두 번의 시각 검토를 수행한다. PvP fixture를 실제 온라인 플레이로 주장하지 않는다.
- macOS 테스트와 앱 빌드, layout/diff 검사, 리소스 해시·문서 링크 검증. 펫 앱은 실행하지 않는다.

## 자료

- Nintendo SoulSilver 공식 설명서 인쇄 11–12쪽(PDF 7쪽): https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_SoulSilver
- 원작 HP/EXP 구현: https://github.com/pret/pokeheartgold/blob/master/src/battle/battle_hp_bar.c
- 원작 기술 순서: https://github.com/pret/pokeheartgold/blob/master/files/battledata/script/subscript/subscript_0001_UseMove.s
- 이미지 분류: https://github.com/PokeAPI/sprites/blob/master/README.md
- 공개 reference sheet(재배포 허가로 해석하지 않음): https://www.spriters-resource.com/ds_dsi/pokemonheartgoldsoulsilver/

현재 지식 문서 docs/design/hgss-interface.md, 기존 배틀 animation 스펙, 리소스 출처/제3자 고지 및 조작 가이드를 함께 갱신한다.

## 실행 증거 (2026-11-05)

- `make macos-test`: Domain 45, TokenUsageTracking 11, Presentation 43 = 99개 통과.
- macOS `PokeAIlday` scheme 앱 빌드 통과. 펫 앱은 실행하지 않았다.
- `python3 scripts/import-hgss-battle-sprites.py`: 151 front + 151 back + 151 multi-frame APNG, 총 3,074,281바이트 검증.
- 실제 생산 컴포넌트의 512×768px 상·하단 PNG, 266×408px compact 셸 및 입장/공격/포획 GIF를 offscreen 출력했다. 시각 검토 2회에서 취소 버튼 label 크기와 포획 볼 정수 배율을 보완했다.
- HP 20/50% 경계·최고 레벨 EXP·입장 좌표·피격 점멸·Reduce Motion·receipt 중복·누락 이미지 fallback을 회귀 검증한다.
- 서버/DB 규칙은 변경하지 않아 API 테스트는 이번 UI 변경에서 재실행하지 않았다. UI EXP 표시는 기존 토큰 성장 값을 사용한다.
- 생성 파일은 `docs/generated/hgss-audit/hgss-battle-main.png`, `hgss-battle-moves.png`, `hgss-battle-compact-panel.png`, `hgss-battle-reproduction.gif`다. `hgss-link-fixture.png`는 미연결 PvP 표시 예시다.

2026-11-05 날씨 후속: [날씨 스펙](../archive/specs/2026-11-05-hgss-weather.md)에 따라 기존 전장 안에 쾌청/비/모래바람/싸라기눈을 표현한다. 서버 HP·기간만 재생하며 Reduce Motion은 정적 색조로 표현한다. 새 상태 패널이나 조작 버튼은 추가하지 않는다.
