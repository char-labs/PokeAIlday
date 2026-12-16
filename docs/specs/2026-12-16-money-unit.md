# Change spec: 돈 단위를 한국어는 "원", 영어는 "$"로 맞추기

Status: Implemented (2026-12-16 테스트, 실제 앱 확인 남음)
Owner: char-yb
Approval: 2026-12-16 사용자 — "한글판에서는 상점에서는 일본 화폐 단위 엔이 보이는데, 트레이너 카드에는 한국 화폐 단위 원이야. 원으로 단위 맞춰줘. 그리고 영문판에서는 원이 아니니 다른 형식으로 단위 맞춰서 개발 진행"
Current contract: [macOS 한·영 문구](2026-11-13-macos-localization.md)

## Change and acceptance

1. 한국어 화면의 돈은 모두 숫자 뒤에 "원"을 붙인다(`{n}원`). 상점 목록·소지금·합계·구입 확인, 라운지 자판기, 체육관 도전 상금, 배틀에서 지거나 상금을 건넬 때, 상점 접근성 이름에 남아 있던 "¥"와 "엔"을 바꾼다.
2. 영어 화면의 돈은 모두 숫자 앞에 "$"를 붙인다(`${n}`). 이미 트레이너 카드·배틀 대사가 쓰던 형식이고, "¥"가 남아 있던 체육관 상금·구입 확인·새 버전 안내를 맞춘다.
3. 영어 번역 없이 "¥"를 하드코딩하던 옛 배틀 패배 문구도 같은 규칙의 번역 문구로 바꾼다.
4. BP로 사는 교환소(`{n} BP`)는 바뀌지 않는다.

Non-goals: 천 단위 쉼표, 원작 영어판의 포켓달러 기호(₽ 모양) 글꼴, 저장 데이터·금액 계산.

## Constraints and open decisions

- 영어는 원작 HGSS 영어판이 쓰는 포켓달러 기호 대신 "$"를 쓴다. 앱 글꼴에 그 기호가 없고, 영어 문구 대부분이 이미 "$"를 쓰고 있었다.

## Evidence and completion

- Targeted checks: `LocalizationTests.moneyUsesOneUnitPerLanguage`(번역 표에 ¥·`}엔`이 없고 `{money}원`이 "500원"/"$500"), 상점·라운지·체육관 화면 테스트의 기대 문구 갱신.
- Verification scope/date and skipped checks: 2026-12-16 별도 worktree에서 PetDomain 733개, PetPresentation의 `HGSSVisualAuditTests`·`ShopKeyboardTests`·`LoungeExchangeScreenTests`·`ItemIconVisualTests`·`HGSSDefeatTimelineTests`·`RevivalItemPresentationTests` 통과. `shop.png`(1200원), 영어 `shop-quantity-description-english-artwork-greatBall.png`($600), `trainer-card-front.png`(5000원)을 눈으로 확인했다. 상점 금액 칸은 `hgssFit`으로 줄어들어 최대 소지금 999,999원도 넘치지 않는다. PetPresentation 전체와 실제 앱 확인은 하지 않았다.
- Current contracts/tests/ADR/QA updated: 이 스펙과 번역 표(`localization-en.json`).
