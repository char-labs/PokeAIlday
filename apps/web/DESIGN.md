# Pixel companion landing

사용자가 거부한 다크 SaaS 구성을 대체한다. 한글 Galmuri11과 실제 HGSS 스프라이트를 사용한 게임 메뉴 스타일이다.

- 배경 #f4f1dd, 본문 #293c36, 녹색 #376c53, 필드 #c8dea5.
- 2–3px 프레임, 사각 버튼, 대화창 이중 테두리. 이미지 pixelated.
- 첫 화면은 소개와 포켓몬 선택 미리보기. 상단 다운로드 버튼만 유지한다.
- 미리보기는 실제 앱 캡처로 표시하지 않는다. 6개 선택 버튼은 이름과 aria-pressed 상태를 제공한다.
- 모바일은 한 열, 700px 전환. 모션 감소 시 스프라이트 움직임을 끈다.
- 한국어·영어 정적 페이지의 데스크톱·모바일 Chrome 렌더링을 확인했다. 검증 근거는 [웹 다국어 사양](../../docs/archive/specs/2026-11-10-web-localization.md)에 기록한다.

## Mobile refinement

700px 이하 본문·FAQ 14px, 보조 문구 11–12px. 주요 터치 높이 44px 이상. 파티 선택은 3열 2행. 지원 범위 표는 세로 정보 묶음으로 전환하며 각 셀에 라벨을 표시한다. 이전 CUA 검증은 중단되었지만 2026-11-10 Playwright로 320–1440px 뷰포트 및 양 언어 스크린샷을 확인했다. 실물 휴대폰 검증은 수행하지 않았다.

## Korean voice

기능 설명은 짧고 구체적인 해요체. CLI·토큰·XP 같은 대상 사용자에게 익숙한 용어는 유지한다. 모험이라는 추상어를 모든 섹션에서 반복하지 않는다. 캐릭터 대사는 반말로 분리하고 제품의 실제 상태 안내와 혼동하지 않는다. 공개 배포 전에는 즉시 설치가 가능하다고 표현하지 않는다.

## Font weight

Galmuri11 regular를 400, Galmuri11-Bold를 700으로 각각 등록한다. 제목·브랜드·주 메뉴·버튼·포켓몬 이름·FAQ 질문은 실제 볼드 파일을 사용하고 긴 본문은 regular로 유지한다. 사용자 요청에 따른 두께 보완이며 합성 볼드나 텍스트 외곽선은 사용하지 않는다.

## 비영리 운영 안내

푸터에 비공식·비영리 팬 프로젝트임을 상시 표시한다. 광고·유료 판매·인앱 결제·후원을 포함해 어떠한 방식으로도 수익을 창출하지 않는다는 운영 원칙과 권리 귀속을 함께 명시한다. FAQ의 공식 서비스 여부 답변에도 같은 내용을 유지한다. 비영리 운영을 저작권 허가나 법적 면책으로 표현하지 않는다. 사용자 요청에 따른 문구 명확화이며 기능이나 수익 모델을 새로 추가하는 변경이 아니다.

## Language selection

헤더 맨 오른쪽에 다운로드를 두고 그 왼쪽에 `Language` 버튼을 배치한다. 버튼 아래로 `한국어`, `English` 링크가 펼쳐지며 현재 언어는 녹색 배경과 `aria-current`로 표시한다. 버튼·언어 링크는 최소 44px 터치 영역과 키보드 포커스를 제공한다. Esc·외부 클릭·포커스 이탈로 닫힌다. 좁은 모바일에서는 브랜드, 언어·다운로드, 섹션 탐색을 각각 한 행에 배치한다. 언어 목록은 왼쪽, 다운로드 목록은 오른쪽에 맞춰 화면 밖으로 벗어나지 않게 한다. 영문에서도 기존 Galmuri와 픽셀 레이아웃을 유지한다.

언어 메뉴 버튼은 한국어 페이지에서 `언어`, 영어 페이지에서 `Language`로 표시한다.

## Share image and icons

Link previews use a 1200×630 OG/Twitter image per language (`/og-image.png`, `/en/og-image.png`): the paper background, the bold Galmuri brand with a small framed macOS-only note (`macOnlyNote`), the hero copy in a framed dialog box, and the six landing sprites on the field band. The favicon (`/icon.png`, transparent 32px) and Apple touch icon (`/apple-icon.png`, 180px on the paper colour) use the Poké Ball item sprite. All four are rendered at build time by `src/app/share-image.tsx` from `public/sprites` and the Galmuri fonts, so the internal build uses its restored sprites and the public source uses its generated replacements; no image files are committed. Sprites are drawn through SVG with nearest-neighbour scaling to keep pixels sharp. Files use `.png` paths so plain static hosting serves `image/png`, and absolute URLs use the production domain `https://pokeailday.vercel.app`.
