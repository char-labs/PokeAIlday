# Change spec: macOS 앱 한국어·English 지원과 언어 설정

Status: Implementing
Owner: product owner
Approval: 2026-11-13 사용자 요청 — macOS 앱 영어 지원과 UI 언어 설정, 이후 언어 추가를 고려한 구조. 같은 날 선택: 기본값은 시스템 언어, 변경 즉시 적용, 게임 데이터까지 전체 번역. 추가 지시: 기술명·포켓몬 정보는 원작 HeartGold와 동일한 표기를 조사해 사용한다.
Current contract: [macOS 조작 가이드](../guides/macos-controls.md), [HGSS 디자인](../design/hgss-interface.md)
Related plan: [../plans/2026-11-13-macos-localization.md](../plans/2026-11-13-macos-localization.md)

## Change and acceptance

macOS 앱은 지금까지 한국어만 표시했다. 이 변경으로 한국어와 English를 지원하고, 사용자가 앱 안에서 언어를 고를 수 있게 한다.

- **설정 위치**: 계정 화면(로컬 모드에서는 "저장·설정")에 언어 선택을 둔다. 선택지는 `시스템 언어`, `한국어`, `English`이며 언어 이름은 각 언어 고유 표기로 보여 준다.
- **기본값**: `시스템 언어`. macOS 선호 언어 목록에서 앱이 지원하는 첫 언어를 고른다. 일치하는 언어가 없으면 English를 쓴다.
- **즉시 적용**: 선택하면 재시작 없이 열려 있는 패널, 메뉴, 전투 HUD가 새 언어로 다시 그려진다. 이후 생성되는 대화, 알림, 대화상자도 새 언어를 쓴다. 이미 기록된 전투 로그 문장은 기록할 때의 언어로 남는다.
- **범위**: 메뉴, 버튼, 안내, 전투·포획·진화·학습 대화, 알림, 업데이트·계정 화면과 접근성 레이블. 포켓몬·기술·특성·성격·도구·타입 이름과 기술·도구 설명도 포함한다.
- **원작 표기**: English 게임 데이터와 전투 문구는 고정 리비전 `pret/pokeheartgold@e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`의 HGSS 영문 메시지 뱅크를 출처로 쓴다. 포켓몬 이름은 원작처럼 대문자로 쓰고(`BULBASAUR`), 기술명은 4세대 표기를 그대로 쓴다(`DoubleSlap`, `ThunderShock`, `Hi Jump Kick`, `Faint Attack`). 기술 설명은 원작 줄바꿈만 공백으로 합친다.
- **유지할 것**: 저장 식별자, 서버 계약과 능력치 계산은 바꾸지 않는다. 분석 이벤트 속성값은 언어 설정과 상관없이 기존 한국어 라벨을 유지한다([제품 가치 측정](2026-11-09-product-value-metrics.md)). HP·PP·EXP·Lv. 같은 게임 약어와 GitHub 같은 서비스명도 그대로 둔다.

수용 기준:

1. 처음 실행할 때 macOS 선호 언어가 한국어면 한국어, 그 밖에는 English로 표시한다. 설정에서 고른 값은 재실행 뒤에도 유지된다.
2. 언어를 바꾸면 재시작 없이 현재 화면 문구가 바뀌고, 진행 상태와 열린 메뉴 위치는 유지된다.
3. English 화면에는 의도된 고유 표기(`한국어` 선택지)를 빼면 한글이 남지 않는다. 한국어 화면의 기존 문구와 조사 처리는 회귀하지 않는다.
4. English 기술명, 기술 설명, 포켓몬, 특성, 성격, 도구 이름은 고정 HGSS 메시지 뱅크와 ID 단위로 일치한다.
5. 언어별 카탈로그에 빠진 번역이 있거나 자리표시자가 다르면 테스트가 실패한다.
6. English 문구가 HGSS 고정 레이아웃에서 잘리거나 넘치지 않는다. 주요 화면 캡처로 확인한다.

Non-goals: 3번째 언어 추가, 서버·웹 응답 언어 변경, 한국어 표기를 한국판 HGSS 원문으로 교체(아래 미결 사항).

## Constraints and open decisions

- **확장 구조**: `AppLanguage`가 지원 언어 목록을 갖는다. UI·대화 문구는 한국어 원문을 키로 쓰는 언어별 카탈로그(`PetDomain/Resources/localization-<code>.json`)로 번역하고, 게임 데이터는 언어별 표(`game-text-<code>.json`, 영문은 `scripts/import-hgss-english-text.py`로 생성)로 분리한다. 같은 한국어 원문이 뜻에 따라 다르게 번역돼야 하면 `L10n.t("상태", context: "summary-tab")`처럼 맥락을 붙이고, 다른 언어 카탈로그는 `상태#summary-tab` 키를 쓴다. 번역이 빠진 키와 게임 데이터 항목은 English, 그다음 한국어 원문 순으로 대체한다(완전성 테스트가 출시 전에 빠진 항목을 잡는다). 전투 상태 약어(`PAR` 등)는 `status-badge` 맥락 키로 언어마다 정하며, 없으면 English 약어를 쓴다. 새 언어를 추가하려면 `AppLanguage` 케이스, 카탈로그 파일, 게임 데이터 파일을 더하면 된다. 완전성 테스트가 빠진 키를 잡는다.
- **조사 처리**: 한국어 템플릿은 `{name|이/가}`처럼 조사 표식을 쓰고, 기존 `LearningText` 규칙으로 해석한다. 다른 언어에서는 표식을 무시한다.
- **Apple String Catalog를 쓰지 않는 이유**: 앱 안에서 즉시 언어를 바꿔야 하고, 도메인 계층에서 만든 문장에 한국어 조사 처리가 필요하다. 이 두 가지를 런타임 카탈로그 한 곳에서 처리한다. 카탈로그는 의존성 없는 JSON이다.
- **개인정보**: 언어 선택은 이 Mac의 `UserDefaults`에만 저장하며 전송하지 않는다.
- **호환성**: 이 변경 전에 쓰던 `battle-display-language` 비교용 설정은 앱 언어로 통합하고 더 이상 읽지 않는다. 저장 파일 형식은 바뀌지 않는다.
- **미결(후속)**: 한국어 이름은 기존 PokeAPI 한국어 명칭을 유지한다. 한국판 HGSS 텍스트는 공개된 고정 소스가 없어 원작 대조를 하지 못했다. 원문 출처가 확보되면 별도로 결정한다.

## Evidence and completion

- Targeted checks and acceptance evidence (2026-11-13):
  - PetDomain 345, PetPresentation 481, GameSyncClientTests 51, DesktopPetWindow 3, TokenUsageTracking 20, AppUpdates 8, GameNotifications 8개 테스트 통과. 앱 Debug 빌드 성공.
  - 수용 기준 1·5: `LocalizationTests`가 시스템 언어 해석, 저장값 왕복, 키·자리표시자 완전성, 한글 잔존, 미사용 키, 맥락 키를 검사한다.
  - 수용 기준 3·4: `EnglishBattleTextTests`가 HGSS 원문 표기와 함께, 도감 1~151번(5 간격) 야생 배틀 전 과정에서 한글이 나오지 않는지 확인한다.
  - 수용 기준 6: `HGSSVisualAuditTests.localizedScreensRenderOffscreen`이 언어 설정(시스템·한국어·English 선택 상태), 요약 3쪽, 가방, 전투 메인·기술 선택, 키보드 도움말 화면을 한국어와 English로 렌더링한다(`docs/generated/hgss-audit/{ko,en}-*.png`, git 제외). 육안으로 잘림이나 넘침이 없음을 확인했다.
- Verification scope/date and skipped checks: 2026-11-13 오프스크린 렌더링과 단위 테스트로 확인했다. 수용 기준 2(실제 앱에서 즉시 전환할 때 열린 메뉴 위치가 유지되는지)와 macOS 알림·경고창의 English 문구는 실제 앱으로 수동 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 조작 가이드](../guides/macos-controls.md#언어), [HGSS 디자인](../design/hgss-interface.md), [제3자 고지](../../THIRD_PARTY_NOTICES.md)
- Unresolved follow-ups and their active destination: 한국판 HGSS 원문 대조 — 이 spec의 미결 항목
