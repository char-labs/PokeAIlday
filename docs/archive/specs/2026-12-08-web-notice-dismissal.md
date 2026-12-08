# Change spec: 웹 알림 배너 닫기

Status: Verified
Owner: char-yb
Approval: 2026-12-08 사용자 요청.
Current contract: [웹 제품 계약](../../../apps/web/PRODUCT.md)

## Change and acceptance

- 알림 배너의 오른쪽 X 버튼으로 닫는다. 한국어·영어 페이지에서 키보드로도 누를 수 있다.
- 같은 브라우저에서 이미 열린 탭, 새 탭, 새로고침과 언어 전환에도 해당 공지가 닫혀 있다.
- 저장 기록이 없는 브라우저 프로필이나 새 시크릿 세션에서는 배너가 보인다.

## Constraints and open decisions

- 공지 ID를 두 언어에서 공유하고 사이트의 로컬 저장소에 닫기 상태를 기록한다. 새 공지는 새 ID를 쓴다.
- 저장소를 쓸 수 없어도 현재 페이지에서 배너를 닫을 수 있다.
- 기존 [배너 스펙](../../specs/2026-12-07-web-update-news-and-notice.md)의 닫기 버튼 제외 범위를 갱신한다.

## Evidence and completion

- 2026-12-08 `make web-build`로 정적 페이지를 생성했다. Turbopack 캐시를 임시 경로로 옮겨 기본 빌드를 다시 실행했다. `pnpm --dir apps/web build --webpack`도 통과했다.
- 로컬 Chrome에서 키보드로 닫기, 이미 열린 다른 언어 탭 동시 반영, 새로고침, 새 탭에서 번들 로딩 전부터 숨김, 새로 만든 시크릿 세션에서 표시, 저장소 차단 시 닫기를 확인했다. 1440px 한국어와 375px 영어를 렌더링하고 모바일의 44×44px 닫기 버튼을 확인했다.
- 동작은 [웹 제품 계약](../../../apps/web/PRODUCT.md), 버튼 배치는 [웹 디자인](../../../apps/web/DESIGN.md)에 기록했다. 운영 배포는 수행하지 않았다.
