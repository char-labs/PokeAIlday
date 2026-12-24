# Change spec: 웹 사용 가이드 페이지

Status: Implemented
Owner: 사용자
Approval: 2026-12-25 사용자 요청("사용가이드도 별도 페이지로 빼서 저번에 업데이트한 가방 디자인부터 사용에 대한 가이드를 넣고 실제 앱 영상까지 포함해서", FAQ 문구 변경 요청)
Current contract: [웹 제품 계약](../../apps/web/PRODUCT.md), [웹 디자인](../../apps/web/DESIGN.md), [macOS 조작 가이드](../guides/macos-controls.md)
Related plan: 없음

## Change and acceptance

1. `/guide/`와 `/en/guide/`가 설치부터 첫 포켓몬 가방, 펫, 야생 배틀, 가방, 라운지, 진화까지 순서대로 알려 준다. 첫 페이지의 가이드 섹션은 이 페이지로 옮기고, 헤더와 첫 화면 링크가 이 페이지로 간다.
2. 설치를 뺀 장마다 실제 앱 화면 영상이 있다. 새로 찍은 영상은 스타팅 가방, 펫 화면, 가방(피카츄에게 상처약), 라운지(간호사 회복)이고 야생 만남과 진화는 [기존 영상](2026-12-25-web-release-notes-and-footage.md)을 쓴다.
3. 메뉴·펫·가방·라운지 영상은 실제 게임 패널을 키와 클릭으로 조작하면서 찍는다(`make web-footage`). 색이 다른 포켓몬은 쓰지 않는다.
4. FAQ의 개인정보 답은 대화와 코드 내용을 서버에 보내지 않고, 로컬 기반 앱이며, 업데이트 개선을 위한 분석 이벤트만 보낸다고 말한다.

## Constraints and open decisions

- "저번에 업데이트한 가방"은 [스타팅 가방 화면](2026-12-18-starter-briefcase-redesign.md)으로 해석했다.
- 게임 패널이 별도 창이라 테스트가 정한 그림 번들을 받지 못했다. `PixelGamePanelPresenter`가 번들을 넘기며, 앱은 기본 번들을 쓰므로 동작이 같다.
- 영상은 `private-assets`에서 복원한다. 다시 찍으면 그 저장소에도 넣는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `WebFootageTests`의 새 영상 4종(한국어·영어) 통과와 장면 확인. 헤드리스 Chrome으로 1440px·390px 한국어, 1440px 밤 모드·320px 영어에서 가로 넘침 없음, 목차 링크, 영상 재생을 확인했다.
- Verification scope/date and skipped checks: 2026-12-25 로컬 정적 빌드. 실제 iPhone Safari는 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `apps/web/PRODUCT.md`, `apps/web/DESIGN.md`
- Unresolved follow-ups and their active destination: 없음
