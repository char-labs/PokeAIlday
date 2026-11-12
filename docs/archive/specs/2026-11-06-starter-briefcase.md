> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 스타팅 선택: D/P 가방 연출

> Status: Verified
> Owner: Product owner
> Last verified against code: 2026-11-06
> Related plan: [구현 계획](../plans/2026-11-06-starter-briefcase.md)

> 첫 진입·선택 후 안내·확인창 키보드 포커스는 [P1 온보딩 스펙](2026-11-06-first-pokemon-onboarding.md)으로 확장했다. 가방 그림과 볼 모션은 이 문서의 기존 정책을 유지한다.

> 입력 준비 상태·후보 유지·단계식 화면 전환은 [P2 입력 개선 스펙](2026-11-06-starter-interaction-polish.md)으로 확장했다.

## Intent

현재 첫 파티 선택의 일반 버튼·아이콘 구성을 가방 속 몬스터볼 세 개를 탐색하는 첫 만남 경험으로 교체한다. 기존 DS 팝오버·도트 글꼴·키보드 조작 체계를 유지한다.

## Scope

- 빈 파티의 스타팅 선택 화면과 관련 입력, 이미지 로딩 및 테스트.
- 스타팅은 현재 이상해씨·파이리·꼬부기를 유지한다. 신오 포켓몬 추가, 시작 레벨·기술·성장·서버 정책 변경은 제외한다.
- 앱 직접 실행, 배포 및 커밋·푸시는 이번 요청 범위에 포함하지 않는다.

## Proposed behavior and acceptance criteria

1. 256×192 논리 픽셀의 단일 DS 화면을 기존 2배 포인트 스케일에 맞춘다. 가방 내부가 주 화면이고 하단에는 도트 대화창을 둔다. 둥근 카드·SF Symbol 물음표는 사용하지 않는다.
2. 가방 테두리·힌지·내부 받침과 몬스터볼 세 개를 고정 좌표로 배치한다. 기존 아이템 아이콘을 큰 크기로 단순 확대해 주인공 에셋으로 사용하지 않는다.
3. 좌우 방향키/기존 이동 키와 숫자 1–3으로 후보를 변경한다. 선택한 볼만 작은 흔들림과 바닥 그림자 변화로 반응한다. 마우스와 키보드는 같은 선택 상태를 사용한다.
4. 볼 클릭 또는 확인 키로 포켓몬 스프라이트·이름·타입과 “이 포켓몬과 함께할까요?”를 표시한다. 이 단계까지 저장하지 않는다. 최종 “함께하기”에서만 기존 chooseStarter 경로를 한 번 호출한다.
5. “다시 고르기”와 취소/뒤로 키는 가방 선택으로 돌아간다. 팝오버 닫기는 선택을 확정하지 않는다. 키 반복·더블클릭이 확인 단계를 건너뛰거나 중복 저장하지 않도록 한다.
6. 선택 결과가 실제 게임 상태에 반영된 뒤 기존 파티 화면으로 이동한다. 업데이트 차단 등으로 선택이 거부되면 선택 완료로 표시하지 않는다. 다른 기기의 복원으로 파티가 생기면 미확정 후보를 폐기한다.
7. 움직임 감소 설정에서는 정적 커서와 선택 대비로 대체한다. 비표시 상태에서 반복 애니메이션을 정지한다. VoiceOver는 후보 이름·선택 상태·확정/취소 행동을 읽을 수 있다.
8. 스프라이트 파일의 앱 번들 포함과 조회를 검증한다. 이미지 누락 시 물음표 대신 식별 가능한 이름과 도트 볼을 표시하며 테스트로 누락을 검출한다.

## Evidence and decisions

| 내용                                                                                                      | 구분                  | 근거                                                                                                                  |
| --------------------------------------------------------------------------------------------------------- | --------------------- | --------------------------------------------------------------------------------------------------------------------- |
| 현재 세 스타팅 버튼과 Enter는 곧바로 chooseStarter를 호출한다                                             | 코드 확인             | PetView.swift starterSelection 및 party 키 처리                                                                       |
| questionmark.circle은 menuIcon 조회 실패 대체 표시다. 실제 사용자 환경의 실패 원인은 아직 확인하지 않았다 | 코드 확인/미확인 구분 | PetView.swift menuIconView, PokemonSpriteLoader.swift                                                                 |
| 관동 스타팅 메뉴 아이콘·포켓몬 시트는 저장소에 있다                                                       | 파일 확인             | App/Resources/PokemonMenuIcons 및 PokemonSprites의 1·4·7                                                              |
| DS 원작 도입부에 가방이 등장한다                                                                          | 외부 확인             | [Nintendo 공식 Diamond 설명서](https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_Diamond), p.4–5 |
| 원작 가방에서 세 볼 중 하나를 선택한다                                                                    | 외부 참고             | [원작 DS 공략](https://bulbapedia.bulbagarden.net/wiki/Appendix:Diamond_and_Pearl_walkthrough/Section_1)              |
| 가방 모델 자료가 검색되지만 페이지 접근은 403으로 실패했다                                                | 검증 한계             | [모델 자료](https://models.spriters-resource.com/ds_dsi/pokemondiamondpearl/asset/306595/)                            |
| 정확한 원작 흔들림 프레임·좌표·타이밍은 아직 미검증이다                                                   | 미확인                | 구현 전 영상/모델 추가 확인 필요. 확인하지 않은 수치를 원작 값으로 표기하지 않는다                                    |
| 현재 관동 세 종을 유지하며 가방 선택 연출을 적용한다                                                      | 승인된 결정           | 사용자 요청의 외관/조작 범위에 맞춘 기본안                                                                            |

## Implementation approach

추가 코드 확인: 데스크톱의 파티가 없는 진입 화면은 이미지 로딩과 무관하게 `questionmark.circle.fill`을 의도적으로 표시하고 있었다. 이를 작은 가방과 첫 포켓몬 안내로 교체한다. 메뉴 아이콘 로딩은 하위 디렉터리/루트 번들을 모두 조회하도록 보강하며, 새 스타팅 미리보기는 기존 HGSSBattleSpriteStore를 사용한다.

- 기존 PetView에서는 화면 분기만 연결하고 StarterSelectionState, StarterBriefcaseView, StarterBallMotion 등 책임별로 분리한다.
- 시간에 따른 흔들림은 결정적인 presentation 값으로 계산하고 게임 데이터와 분리한다. 포켓몬 확정만 기존 저장 경로에 연결한다.
- 가방 및 볼 원본 자료를 검증할 수 있으면 출처·버전·해시를 기록한다. 확보하지 못한 원작 리소스는 확보했다고 주장하지 않는다. 대체 제작이 필요하면 원작과의 차이를 명시한 시안을 확인받는다.
- 원작 3D 모델을 그대로 실행하는 엔진을 도입하기 전에, 기존 네이티브 렌더링으로 고정 시점의 가방 레이어·볼 프레임을 표현할 수 있는지 확인한다.

## Documentation impact

- docs/guides/macos-controls.md: 스타팅 탐색·확인·취소 키.
- docs/README.md: 구현 후 현재 스펙 링크.
- ASSET_SOURCES.md 및 THIRD_PARTY_NOTICES.md: 새 외부 에셋이 들어갈 경우 출처.
- 과거 스타팅 카드 설명을 포함한 2026-11-01-gen4-kanto-battle-design.md: 해당 UI의 대체 스펙 링크.

## Verification

- 순수 상태 테스트: 이동·확인·취소·반복 입력·이미 소유한 파티·단일 확정.
- 모션 테스트: 선택된 볼만 움직임, 시간 경계 및 움직임 감소.
- 번들 테스트: 세 포켓몬과 신규 가방/볼 리소스의 실제 로딩.
- 앱을 띄우지 않는 offscreen 렌더: 기본 가방, 각 선택, 확인창, 누락 대체, 움직임 감소. 도트 경계·자르기·대화창 가독성 검사.
- 대상 macOS 테스트 및 앱 빌드, git diff --check. 앱 직접 실행 금지 유지.

### 실행 결과와 검증 범위

- `PetPresentation` 테스트 72개 통과: 새 선택 상태·중복 확정·취소·움직임 감소와 기존 키보드 라우터 회귀 검사 포함. `/tmp/starter-tests-final.log`.
- 최종 “첫 포켓몬” 문구로 시각 테스트 1개 재실행 통과. `/tmp/starter-copy-check.log`.
- `PokeAIlday` 앱 unsigned 빌드 통과. `/tmp/starter-copy-build.log`. 완성된 앱 번들의 메뉴 아이콘과 HGSS 정면 스프라이트(1·4·7)가 소스와 바이트 단위로 일치함을 확인.
- 선택·확인·이미지 누락·움직임 감소·진입 안내 9개 offscreen 렌더 생성. 선택 장면, 세 종 확인창, 이미지 누락 및 최종 진입 안내를 시각 검사했다. 출력은 Git 제외 `docs/generated/hgss-audit/`에 있다.
- 업데이트/계정 작업 차단은 기존 disabled 상태와 확정 콜백 guard를 유지한다. 외부 파티 복원은 빈 파티 화면 조건과 확인 직전 guard로 차단하는 코드를 검토했다. 실제 서버 복원과 키보드/마우스·VoiceOver 실사용은 앱 직접 실행 금지에 따라 수행하지 않았다.
- `make layout-check`, `git diff --check` 통과. 게임·서버 규칙을 변경하지 않았으므로 API 검사는 범위 밖이다.

## Change record

- 2026-11-06: 현재 코드와 원작 자료 조사, 설계 초안. 사용자가 구성 승인. 원본 자료 조사와 도트 재구성을 함께 진행하도록 승인(“1,2”).
- 2026-11-06: 가방·선택 모션·확인 흐름 구현 및 검증. 사용자 요청에 따라 “첫 친구” 표현을 “첫 포켓몬”으로 변경.

- 원본 자료 추가 확인: pret/pokeplatinum revision `80c83a6f1df01bf7404b6d50979bb286ce101433`, `src/choose_starter/choose_starter_app.c`의 ChangePokeballChoice 및 UpdateSelectedPokeballAnimation. 좌우 끝에서 멈추며 선택한 볼만 반복 애니메이션을 갱신한다. Platinum의 역분석 자료이며 D/P 프레임 동일성의 근거로 사용하지 않는다. `ev_pokeselect.narc`에서 BMD0 모델 및 BCA0 애니메이션 멤버 존재를 확인했으나 모델을 앱에 포함하거나 원작 렌더를 실행하지 않는다. 코드 작성 도트 가방·볼로 고정 시점 연출을 재구성한다.

### 데스크톱 초대 화면 개선 (2026-11-06)

사용자 승인: 첫 포켓몬 안내를 확대하고 각진 바탕과 텍스트의 흰 배경을 제거한다.
- 빈 프로필의 데스크톱 표면은 180×136pt, 가방 그림은 160×89pt로 표시한다.
- 가방 선택 화면의 배경은 유지하며 데스크톱 초대 그림만 투명 배경을 사용한다.
- 안내는 배경 없는 흰 글자와 어두운 그림자로 표시한다.
- 실제 패널 크기를 게임 상태에 맞춰 갱신하고 포켓몬을 선택하면 기존 112×112pt로 돌아간다.
- 기존 클릭·드래그 및 선택 확정 동작과 메뉴·배틀 배율을 유지한다.

검증: PetPresentation 테스트와 Release 앱 빌드 통과 (`/tmp/starter-invitation-tests.log`, `/tmp/starter-invitation-build.log`). 180×136pt offscreen 렌더의 크기와 잘림을 확인했고, 설치된 새 앱에서 밝은 바탕의 투명 가방·문구를 computer use로 확인했다. 실제 프로필의 포켓몬 선택은 수행하지 않았다.

### 가방·볼 입체 도트 개선 (2026-11-06)

사용자 요청에 따라 기존 황금색 가방·세 볼 구성에 입체감을 강화한다. 좌상단 광원, 뚜껑과 본체의 두께, 내부 홈의 접촉 그림자, 금속 모서리의 단계형 반사광을 사용한다. 볼은 구면 법선에 따른 밝기를 제한된 도트 팔레트로 양자화하고 곡면 띠·버튼·반사광을 표현한다. 선택 영역·모션·확정 흐름과 180×136pt 데스크톱 규격은 유지한다. 선택 화면과 작은 투명 초대 화면을 렌더링하고 Presentation 테스트 및 Release 빌드로 검증한다.

추가 승인: 그림자와 자연스러운 애니메이션. 선택한 볼의 움직임은 2.4초 주기의 부드러운 상승·흔들림·휴식으로 변경하고 높이에 따라 접촉 그림자를 조절한다. 데스크톱 가방은 4초 주기, 최대 3pt 부유와 연동 그림자를 사용한다. 30fps로 갱신하고 동작 줄이기에서는 모든 움직임을 중지한다.

검증 결과: Presentation 83개 테스트 통과 (`/tmp/starter-depth-tests.log`), Release 빌드 및 설치 앱 서명 검사 통과 (`/tmp/starter-depth-build.log`). 선택 화면과 데스크톱 초대 화면을 offscreen 및 실제 앱에서 확인했다. 실제 포켓몬 확정은 수행하지 않았다. 움직임 감소·비선택 정지·유효하지 않은 시간 처리는 기존 모션 테스트로 확인했으며 전체 애니메이션 주기의 동영상 검증은 수행하지 않았다.

### 사용자 이미지 기준 재구성 (2026-11-06)

새 참조 이미지에 맞춰 높게 선 뚜껑, 갈색 가죽 안감과 내부 포켓, 황금 테두리·은색 잠금장치, 바닥의 천·지도·청록색 수첩으로 변경한다. 볼은 좌후방·중앙전방·우후방의 삼각형 배치이며 렌더 좌표를 클릭 영역도 공유한다. 기존 도트 명암·흔들림·부유·동작 줄이기는 유지한다. 원본 모델 추출이 아닌 제공 이미지 구도의 네이티브 도트 재구성이다.

참조 재구성 검증: Presentation 83개 테스트, Release 빌드, 설치 앱 서명 검사 및 `git diff --check` 통과. `/tmp/starter-reference-tests.log`, `/tmp/starter-reference-build.log`. 실제 앱의 가방 선택 구도를 확인하고 전방 파이리 볼 클릭 → 미리보기 → 다시 고르기까지 검증했다. 포켓몬 확정과 저장 데이터 변경은 하지 않았다.

### 가방 위 포켓몬 확인 연출 (2026-11-06)

사용자 참조 이미지 승인: 기존 좌우 설명 화면을 가방 배경 + 중앙 흰 원 + 포켓몬 스프라이트로 교체한다. 하단 대화창에는 포켓몬 소개를 강조색으로, 선택 질문을 본문색으로 표시한다. 기존 함께하기/다시 고르기, 0.5초 중복 확정 방지, 누락 이미지 대체 및 키보드 조작을 유지한다. 전체 512×384 논리 규격을 유지한다.

소개줄은 타입 대신 한국어 도감 분류 + 이름으로 표시한다. 분류는 공식 한국어 소개 기준: [이상해씨](https://www.pokemonsleep.net/ko/diagnosis/bulbasaur/) 씨앗포켓몬, [파이리](https://www.pokemonsleep.net/ko/diagnosis/charmander/) 도롱뇽포켓몬, [꼬부기](https://www.pokemonsleep.net/ko/diagnosis/squirtle/) 꼬마거북포켓몬. 확인 화면은 배경 264pt + 대화 영역 120pt로 조정해 소개·질문·버튼이 잘리지 않도록 한다.

확인 연출 검증: Presentation 테스트 83개 및 Release 빌드 통과 (`/tmp/starter-circle-tests.log`, `/tmp/starter-circle-build.log`). 세 스타팅·누락 이미지·확정 대기 offscreen 렌더를 생성하고 파이리 화면의 문구·버튼 잘림을 수정했다. 설치 앱에서 파이리 볼 → 흰 원 확인 화면 → 다시 고르기를 검증했으며 실제 스타팅은 확정하지 않았다.
