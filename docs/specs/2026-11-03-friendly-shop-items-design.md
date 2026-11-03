# Feature Spec: 프렌들리숍 상품 정책

> Status: Implemented upstream; 정책 차이 기록
> Owner: maintainer
> Last verified against code: 2026-11-04

## Intent

프렌들리숍 상품과 가격, 해금 조건의 기준을 코드와 같은 위치에 기록한다. 구현은
`StoreCatalog`와 `Inventory`가 담당한다.

## Current behavior

- 상품은 `StoreCatalog.offers`의 16종이며 볼 3종, 상처약 4종, 상태이상 치료제 6종,
  에테르 2종, PP에이드로 구성된다.
- 각 상품은 가격, 필요 배지 수, 필요 펫 레벨을 가지며 `isUnlocked`로 해금 여부를 판정한다.
- 보유 수량은 `Inventory`가 상품별로 저장한다.

## Differences from the earlier proposal

초기 제안은 볼 3종과 HP 회복 4종의 11개 상품이었고, 에테르를 판매에서 제외하려 했다.
원격 구현은 더 넓은 상품군과 해금 조건을 이미 채택했으므로 이를 기준으로 삼는다.
에테르가 일반 판매품인지는 제품 정책으로 다시 결정해야 하며, 결정 전까지 구현을 따른다.

## Evidence

| Statement | Kind | Evidence |
| --- | --- | --- |
| 상품 16종과 해금 조건이 있다. | current fact | `StoreCatalog.swift` |
| 에테르는 현재 판매된다. | current fact | `StoreCatalog.swift` |
| 에테르를 판매에서 제외한다. | proposal | 미결정 |

## Change record

- 2026-11-04: 원격 `Inventory`·`StoreCatalog` 구현에 맞춰 재작성.
