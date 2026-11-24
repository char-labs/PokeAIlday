# PokeAIlday web

## Platform

web

## Product

한국어 우선 개발자 대상 macOS 팬 펫 소개. 확인된 Claude Code·Codex 작업에 펫이 반응하고 그 작업의 유효 토큰으로 성장한다. 원본 대화·코드·로그를 업로드하지 않으며 계정·게임 상태·활동 크레딧 동기화는 존재한다.

## Confirmed brief

사용자는 PokéRogue와 https://zamarrowski.github.io/claudemon/ 의 도트 게임 감성을 요청했다. TokenPet은 안티 레퍼런스. 왼쪽 홈 로고·소개·가이드, 오른쪽 DMG 다운로드 동선. 일반 다크 SaaS 구성은 거부되었다. 포켓몬·회복·볼 에셋 활용을 명시적으로 허용했다.

## Stack and boundaries

Next.js 정적 빌드의 한국어와 영어 다운로드 버튼은 기본으로 `PokeAIlday-downloads`의 v0.1.6 DMG에 직접 연결된다. 설치 파일은 macOS 14 이상과 Apple Silicon 및 Intel을 지원한다. 빌드 환경에서 `POKEAILDAY_DMG_URL`로 주소를 바꿀 수 있고, 빈 값으로 지정하면 공개 준비 상태를 표시한다. 실제 제품 화면이 아닌 조합 장면은 콘셉트로 표시한다.

공개 소스 스냅샷의 웹 빌드는 프로젝트가 제작한 배포용 픽셀 아트를 사용한다.

## Website languages

기본 URL `/`은 한국어, `/en/`은 영어다. 헤더 맨 오른쪽 다운로드 버튼 왼쪽의 `Language` 버튼을 누르면 `한국어`, `English` 목록이 펼쳐진다. 목록의 언어 링크로 전환하며 새로고침해도 URL의 언어를 유지한다. 브라우저 언어 감지·자동 리다이렉트는 하지 않는다. 본문, 미리보기, 다운로드 메뉴, 접근성 문구와 문서 메타데이터를 함께 번역한다. macOS 앱 언어 설정에는 영향을 주지 않는다.

언어 메뉴 버튼은 한국어 페이지에서 `언어`, 영어 페이지에서 `Language`로 표시한다.

## 검색 노출(SEO)

언어별 `title`·`description`에 `Claude Code`, `Codex`, 맥 포켓몬 데스크톱 펫 계열 검색어를 자연스럽게 넣는다. `/robots.txt`, `/sitemap.xml`(언어 대체 링크 포함), 언어별 `SoftwareApplication` JSON-LD를 정적 빌드에 포함한다. 사이트 주소는 `POKEAILDAY_SITE_URL`(기본 `https://pokeailday.com`, 2026-11-18 전환) 하나로 정한다. `www.pokeailday.com`은 Vercel에서 루트로 308 리디렉션한다. 설치된 앱의 업데이트 피드가 `https://pokeailday.vercel.app/releases/`를 쓰므로 vercel.app의 `/releases/`는 리디렉션 없이 계속 제공한다. vercel.app의 페이지 `/`·`/en/`도 리디렉션하지 않는다(2026-11-24). `pokeailday.com`이 차단된 네트워크에서도 다운로드 페이지가 열리게 하기 위해서다. 검색 대표 주소는 페이지 canonical(`pokeailday.com`)로 정한다. 근거는 [업데이트 예비 주소 스펙](../../docs/specs/2026-11-24-update-feed-fallback-host.md)에 있다. 검색 순위나 검색량은 보장하지 않으며, Search Console 등록과 sitemap 제출은 운영자가 직접 한다. Search Console 소유권 확인용 HTML 파일(`apps/web/public/google45102f6e2bb8ee5f.html`)은 인증 유지를 위해 삭제하지 않는다. 근거는 [웹 SEO 스펙](../../docs/specs/2026-11-15-web-seo.md)에 있다.

## 웹 다운로드 지표

빌드 시 `NEXT_PUBLIC_POKEAILDAY_MIXPANEL_TOKEN`을 설정하면 Mixpanel로 `web_page_viewed`와 `download_clicked`를 보낸다. 언어와 시각을 기록하고, 클릭에는 버튼 위치도 기록한다. 같은 브라우저 탭의 이벤트는 세션 저장소의 무작위 ID로 연결한다. 쿠키와 IP 기반 위치 추정을 사용하지 않으며, 브라우저에서 추적 금지를 켜면 이벤트를 보내지 않는다.

Mixpanel Funnels에서 방문과 클릭을 순서대로 조회한다. GitHub 다운로드 수는 공개 DMG 첨부물의 `download_count`로 조회한다. 직접 링크 유입과 검증 다운로드도 이 수치에 들어갈 수 있으며, 첨부물을 교체하면 새 첨부물의 수치가 집계된다.

```sh
gh api repos/char-labs/PokeAIlday-downloads/releases/tags/v0.1.6 \
  --jq '.assets[] | select(.name == "pokeAIlday.dmg") | .download_count'
```

운영 사이트 검증은 새 탭에서 `?qa=1`을 붙여 시작한다. 해당 탭의 방문과 클릭은 별도 세션 ID와 `traffic_type=qa`로 전송한다. 일반 방문은 `traffic_type=production`으로 전송한다. 운영 퍼널은 QA 세션을 제외한다.

설치 가이드의 **PokeAIlday 열기**는 설치 후 같은 탭에서 첫 실행을 시작하는 링크다. 분석 설정이 켜져 있으면 웹 이벤트에 사용한 무작위 ID를 앱에 전달한다. Finder에서 직접 실행할 수도 있다.
