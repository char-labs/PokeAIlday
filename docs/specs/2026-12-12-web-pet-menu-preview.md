# Change spec: 웹 미리보기에서 펫 우클릭 메뉴 알려 주기

Status: Implemented
Owner: 사용자
Approval: 2026-12-12 사용자 요청("사람들이 펫 우클릭 기능을 잘 모르는 거 같아. 웹 페이지에서 보일 수 있도록 하는 UI") 뒤 "미리보기에서 직접 우클릭" 선택.
Current contract: [웹 제품 계약](../../apps/web/PRODUCT.md), [macOS 조작](../guides/macos-controls.md)
Related plan: 없음

## Change and acceptance

앱의 펫 우클릭 메뉴(펫 고정·미니 펫·이름 표시·경험치 표시·크게·작게)를 방문자가 모른다. 특히 펫은 기본으로 고정돼 있어 고정을 풀어야 AI 작업 중에 돌아다닌다. 첫 화면 DS 위 화면에서 이 메뉴를 직접 열어 보게 한다.

1. DS 위 화면 필드 오른쪽 위에 "펫을 우클릭해 보세요" 버튼이 있다. 펫을 우클릭하거나 이 버튼을 누르면 같은 자리에 펫 메뉴가 열린다(터치 기기와 키보드는 버튼으로 연다).
2. 메뉴 항목과 순서, 이름은 앱과 같다: 펫 고정·미니 펫·이름 표시·경험치 표시, 구분선, 크게 (⌘+)·작게 (⌘−). 체크 초깃값은 앱 기본값(펫 고정·이름 표시·경험치 표시 켬, 미니 펫 끔)이다. 웹에서 의미가 없는 "종료"는 넣지 않는다.
3. 항목을 고르면 메뉴가 닫히고, 켜고 끄는 항목은 체크가 바뀌며, 아래 대화창에 그 항목이 앱에서 하는 일을 한두 문장으로 보인다. 펫을 다른 포켓몬으로 바꾸면 대화창은 그 포켓몬의 대사로 돌아간다.
4. 메뉴는 Esc, 메뉴 밖 클릭으로 닫힌다. 열리면 첫 항목에 초점이 가고 위·아래 화살표로 움직이며, 닫히면 열기 버튼으로 초점이 돌아간다.
5. 한국어·영어 페이지 모두 같은 동작이고, 영어 항목 이름은 앱 영어 문구와 같다.

바꾸지 않는 것: 앱의 메뉴, 미리보기의 포켓몬 고르기와 받기 칸, 분석 이벤트(메뉴 사용은 보내지 않는다).

## Constraints and open decisions

- 미리보기 그림은 바꾸지 않는다(미니 펫·크기 등을 흉내 내지 않음). 앱 화면처럼 가장하지 않고 설명으로 알린다.
- 메뉴는 DS 화면 안(필드 오른쪽 위)에 고정 위치로 띄워 320px 화면에서도 잘리지 않게 한다.

## Evidence and completion

- Targeted checks and acceptance evidence: `make web-build` 통과. 정적 빌드를 Playwright(Chromium)로 열어 확인했다: 필드 우클릭으로 메뉴가 열리고 첫 항목에 초점, ↓·Enter로 미니 펫을 고르면 메뉴가 닫히고 대화창에 설명, 초점은 열기 버튼으로 돌아옴, 다시 열면 미니 펫 체크 켜짐, Esc로 닫힘, 다른 포켓몬을 고르면 대사로 돌아옴. 1280px·390px·320px, 한국어·영어에서 메뉴가 필드 안에 있고 힌트 버튼이 이름표와 겹치지 않는다(420px 이하는 오른쪽 아래).
- Verification scope/date and skipped checks: 2026-12-12 로컬 정적 빌드. 실제 휴대폰(iOS Safari 길게 누르기는 `contextmenu`가 없어 버튼으로만 연다)과 배포본 확인은 하지 않았다. 320px에서 잠만보처럼 큰 그림은 힌트 버튼이 몸 끝을 조금 가린다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `apps/web/PRODUCT.md` 펫 메뉴 미리보기
- Unresolved follow-ups and their active destination: 없음. 2026-12-12 `make web-deploy`로 배포했고 pokeailday.com(한국어·영어)과 pokeailday.vercel.app에서 힌트 버튼을 확인했다.
