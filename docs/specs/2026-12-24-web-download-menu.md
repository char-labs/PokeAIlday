# Change spec: 헤더 다운로드 메뉴와 컴퓨터 감지

Status: Implemented
Owner: 사용자
Approval: 2026-12-24 사용자 요청("다운로드에서 macOS, Window 선택할 수 있도록", "브라우저가 사용자의 데스크톱 PC 사양을 읽을 수 있도록").
Current contract: [웹 제품 계약](../../apps/web/PRODUCT.md), [웹 디자인](../../apps/web/DESIGN.md)
Related plan: 없음

## Change and acceptance

1. 헤더 다운로드 버튼을 누르면 macOS, Windows x64, Windows ARM64 목록이 열린다. 전에는 페이지 아래 다운로드 칸으로 이동했다.
2. 목록 맨 위에 읽은 컴퓨터를 알린다. Apple Silicon Mac, Intel Mac, Windows x64, Windows ARM을 구분하고 맞는 항목에 "이 컴퓨터"를 붙인다.
3. macOS DMG는 Apple Silicon과 Intel 공용이라 항목이 하나다.
4. Windows 항목은 시험판 zip으로 연결한다. 주소가 없는 빌드는 "준비 중"이고 누를 수 없다.
5. 칩을 알 수 없으면 추측하지 않는다. 운영체제만 알리고, 그것도 모르면 고르라고 안내한다. 자동으로 내려받지 않는다.
6. 헤더에서 받으면 `download_clicked`의 `placement`가 `header`다. 읽은 컴퓨터 정보는 보내지 않는다.

## Constraints and open decisions

- Chromium 계열은 User-Agent Client Hints로 칩을 읽는다. Mac의 Firefox는 WebGL 그래픽 이름으로 구분한다. Safari는 모든 Mac에서 같은 값을 주어 칩을 구분할 수 없다. Windows의 Firefox도 구분할 수 없다.
- Windows 빌드는 64비트뿐이라 32비트 Windows에는 추천하지 않는다.
- Windows 테스트가 끝날 때까지 `dev.pokeailday.com`에만 올리고 운영 사이트에는 배포하지 않는다(사용자 결정 2026-12-25). 메뉴와 시험판 문구는 `POKEAILDAY_WINDOWS_BETA=1` 빌드에서만 켜지고, 기본 빌드는 전의 다운로드 버튼과 "준비 중" 안내를 보인다.
- 700px 이하에서는 전처럼 헤더 다운로드 버튼을 숨긴다.

## Evidence and completion

- Targeted checks and acceptance evidence: `node --test apps/web/tests/device.test.mjs`와 `make web-build` 통과. 정적 빌드를 Chromium으로 열어 기기 값 6가지(값은 흉내 냄)와 한국어·영어, Windows 주소가 있을 때와 없을 때, 밤 모드, Esc·Tab·바깥 클릭을 확인했다.
- Verification scope/date and skipped checks: 2026-12-24 로컬 정적 빌드. 실제 Intel Mac, Windows PC, Safari, Firefox에서는 확인하지 않았다. 2026-12-25 `dev.pokeailday.com`에 배포했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `apps/web/PRODUCT.md`, `apps/web/DESIGN.md`
- Unresolved follow-ups and their active destination: Windows 테스트가 끝나면 운영 사이트 배포를 사용자에게 확인하고, 운영에 공개할 때 `messages.ts`의 `windowsBeta` 조건을 없앤다. 정식 빌드가 나오면 `landing-page.tsx`의 주소 두 개와 "시험판" 문구를 함께 고친다.
