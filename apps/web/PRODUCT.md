# PokeAIlday web

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

Claude Code·Codex·Cursor 같은 AI 코딩 도구로 일하는 포켓몬 팬. 한국어 사용자가 우선이고 영어 페이지도 제공한다. 이 사이트의 일은 처음 온 방문자가 무엇인지 이해하고 설치 파일을 받게 하는 것이다(2026-12-07 사용자 확인).

## Product Purpose

AI 도구로 일하는 동안 화면 한쪽에 포켓몬 펫이 함께 있게 하는 데스크톱 앱을 소개하고 내려받게 한다. 성공은 첫 방문자가 운영체제에 맞는 설치 파일을 받는 것이다.

## Positioning

- 실제 AI 작업이 경험치다. 컴퓨터에 남은 AI 코딩 도구의 토큰 사용량이 포켓몬 경험치가 되고, AI가 작업하는 동안 펫이 뛰어다닌다.
- 대화와 코드는 기기 밖으로 나가지 않는다. 토큰 처리는 로컬에서만 하고 원본 대화·코드·로그를 올리지 않는다.
- 비공식·비영리 팬 프로젝트다. 광고·판매·인앱 결제·후원 등 어떤 수익도 내지 않는다.

## Operating Context

방문자는 Claude Code·Codex 같은 AI 코딩 도구를 쓰는 개발 환경에서 링크나 검색으로 들어온다. 지금은 macOS 14 이상(Apple Silicon·Intel) DMG와 Windows 10·11(x64·ARM64) 시험판 zip을 받을 수 있다. 웹·클라우드에서 실행한 AI 작업과 ChatGPT·Claude 채팅은 경험치가 되지 않는다.

## Evidence on Hand

후기, 사용자 수, 언론 보도, 추천 문구는 없다. 페이지에 지어내 쓰지 않는다. 실제로 있는 근거는 업데이트 기록(`src/app/updates.json`)과 GitHub 다운로드 수뿐이며, 다운로드 수는 내부 지표로만 쓴다.

## Product Principles

- 무엇이 경험치가 되고 무엇이 안 되는지 정확히 말한다. 지원 범위를 부풀리지 않는다.
- 사생활 약속(대화·코드를 보내지 않음)과 실제로 보내는 제품 분석 이벤트를 함께 밝힌다.
- macOS 전용으로 읽히게 쓰지 않는다. 받을 수 없는 운영체제는 준비 중으로 정직하게 보인다.
- 공식 서비스로 보이게 하지 않는다. 비공식·비영리와 권리 귀속을 늘 밝힌다.

## Product

한국어 우선 개발자 대상 데스크톱 팬 펫 소개. macOS 설치 파일과 Windows 시험판을 받을 수 있다. 확인된 AI 코딩 도구(Claude Code·Codex·Cursor·Gemini CLI·GitHub Copilot CLI·Antigravity·OpenCode) 작업에 펫이 반응하고 그 작업의 유효 토큰으로 성장한다. 원본 대화·코드·로그를 업로드하지 않으며 계정·게임 상태·활동 크레딧 동기화는 존재한다.

## Confirmed brief

사용자는 PokéRogue와 https://zamarrowski.github.io/claudemon/ 의 도트 게임 감성을 요청했다. TokenPet은 안티 레퍼런스. 왼쪽 홈 로고·소개·가이드, 오른쪽 DS 두 화면에서 포켓몬을 고르고 운영체제별로 받는 동선. 일반 다크 SaaS 구성은 거부되었다. 포켓몬·회복·볼 에셋 활용을 명시적으로 허용했다.

## Stack and boundaries

Next.js 정적 빌드의 한국어와 영어 다운로드 버튼은 기본으로 `PokeAIlday-downloads`의 v0.3.7 DMG(`landing-page.tsx`의 `releaseDmgUrl`)에 직접 연결된다. 설치 파일은 macOS 14 이상과 Apple Silicon 및 Intel을 지원한다. 빌드 환경에서 `POKEAILDAY_DMG_URL`로 주소를 바꿀 수 있고, 빈 값으로 지정하면 공개 준비 상태를 표시한다. Windows는 x64(`releaseWindowsX64Url`, `POKEAILDAY_WINDOWS_X64_URL`)와 ARM64(`releaseWindowsArmUrl`, `POKEAILDAY_WINDOWS_ARM64_URL`)를 따로 두고, GitHub 릴리스의 `.exe`·`.msi`·`.zip` 주소가 있을 때만 받기 링크가 된다. 없거나 다른 주소면 준비 중으로 남는다. 지금은 시험판 zip으로 연결하고 다운로드 칸 아래에 설치 방법을 둔다. Windows 테스트가 끝날 때까지 이 페이지는 `dev.pokeailday.com`에만 올린다. Windows 클릭은 `download_clicked`에 `platform=windows`를 더해 보내고 macOS 클릭 이벤트 모양은 바뀌지 않는다. 정식판이 나오면 `description`·`platformNote`·`windowsAction` 등의 "시험판" 문구를 함께 고친다.

없는 주소는 `src/app/global-not-found.tsx`의 404 페이지(한국어·영어 한 화면, `noindex`)를 보여 준다. 언어별 루트 레이아웃이 둘이라 `experimental.globalNotFound`를 쓴다. 실제 제품 화면이 아닌 조합 장면은 콘셉트로 표시한다.

공개 소스 스냅샷의 웹 빌드는 프로젝트가 제작한 배포용 픽셀 아트를 사용한다.

## Website languages

기본 URL `/`은 한국어, `/en/`은 영어다. 헤더 맨 오른쪽 다운로드 버튼 왼쪽의 `Language` 버튼을 누르면 `한국어`, `English` 목록이 펼쳐진다. 목록의 언어 링크로 전환하며 새로고침해도 URL의 언어를 유지한다. 브라우저 언어 감지·자동 리다이렉트는 하지 않는다. 본문, 미리보기, 다운로드 메뉴, 접근성 문구와 문서 메타데이터를 함께 번역한다. macOS 앱 언어 설정에는 영향을 주지 않는다.

언어 메뉴 버튼은 한국어 페이지에서 `언어`, 영어 페이지에서 `Language`로 표시한다.

## 운영체제와 테마

받기 칸은 macOS(앱 다운로드)와 Windows x64·ARM64(시험판 다운로드)를 함께 보여 준다. 첫 화면 DS 아래 화면과 페이지 끝 다운로드 칸에 같은 칸을 둔다. macOS 아래에 x64와 ARM64 칸이 나란히 놓인다. 페이지 문구는 macOS 전용으로 읽히지 않게 쓰고, 실제 지원 범위(macOS 14 이상, Apple Silicon 및 Intel)만 macOS 칸 옆에 적는다.

헤더 다운로드 버튼은 macOS, Windows x64, Windows ARM64 목록을 연다. 브라우저가 알려 주는 운영체제와 칩을 읽어 맞는 항목에 "이 컴퓨터"를 붙인다. 읽은 값은 화면 표시에만 쓰고 저장하거나 보내지 않는다. Safari와 Windows용 Firefox처럼 칩을 알려 주지 않는 브라우저에서는 추측하지 않고 운영체제만 알린다. [다운로드 메뉴 스펙](../../docs/specs/2026-12-24-web-download-menu.md)

업데이트 소식과 사용 가이드 페이지의 헤더도 같은 목록을 연다. 두 페이지 본문의 받기 버튼은 Mac에서 누르면 설치 파일을 바로 받고, 다른 기기에서는 다운로드 칸으로 이동한다. 브라우저가 칩을 알려 주면 macOS 칸에 "Apple Silicon용" 또는 "Intel용"을 붙인다. "DMG"라는 말은 방문자가 잘 몰라 화면에 쓰지 않는다(2026-12-25 사용자 결정).

라이트가 기본이다. 헤더 스위치로 밤 모드를 켜면 남색 하늘과 픽셀 별이 깔리고, 선택은 이 브라우저에 남는다. 시스템 다크 설정은 따르지 않는다. [재구성 사양](../../docs/specs/2026-12-07-web-redesign-ds-night.md)

## 펫 메뉴 미리보기

첫 화면 DS 위 화면의 펫을 우클릭하거나 필드의 "펫을 우클릭해 보세요" 버튼을 누르면 앱의 펫 우클릭 메뉴(펫 고정·미니 펫·이름 표시·경험치 표시·크게·작게, 체크는 앱 기본값)가 열린다. 항목을 고르면 체크가 바뀌고 대화창에 앱에서 하는 일을 보인다. 미리보기 그림은 바꾸지 않고 분석 이벤트도 보내지 않는다. 좁은 화면(420px 이하)에서는 버튼이 필드 오른쪽 아래로 간다. [펫 메뉴 미리보기 스펙](../../docs/specs/2026-12-12-web-pet-menu-preview.md)

## 게임 화면 영상

첫 페이지와 업데이트 소식 페이지는 앱의 실제 게임 화면을 영상으로 보여 준다. `make web-footage`가 앱의 화면 코드로 한국어·영어 영상을 화면 밖에서 그려 `public/sprites/footage/`에 넣는다. 인기 포켓몬을 일반색으로만 쓴다. 게임 그림이라 Git에 넣지 않는다. 첫 화면의 고르기 미리보기에는 별도 안내 문구를 두지 않는다. [영상·업데이트 소식 스펙](../../docs/specs/2026-12-25-web-release-notes-and-footage.md)

## 업데이트 소식과 알림 배너

헤더 메뉴는 서비스 소개 · 사용 가이드 · 업데이트 소식 · FAQ다. 사용 가이드는 `/guide/`(영어 `/en/guide/`) 페이지다. 설치, 첫 포켓몬 가방, 펫 설정, 야생 배틀, 가방, 라운지, 진화를 실제 앱 화면 영상과 번호 순서로 알려 주고 자주 쓰는 키를 정리한다. 내용은 `guide-page.tsx`에 있으며 버튼·메뉴 이름은 앱에 나오는 말을 그대로 쓴다. 앱의 조작이 바뀌면 함께 고친다. 첫 페이지에는 가이드 섹션을 두지 않고 GitHub 프로필 펫 안내(`#github-pet`)는 첫 페이지에 남긴다. [사용 가이드 페이지 스펙](../../docs/specs/2026-12-25-web-guide-page.md) 헤더의 업데이트 소식은 `/updates/`(영어 `/en/updates/`) 페이지로 가고, 첫 페이지의 업데이트 소식(`#updates`)은 최근 3개와 이 페이지 링크를 보여 준다. 페이지는 모든 버전을 0.4·0.3 묶음으로 나눠 한 문장씩 목록으로 보인다. 새 묶음의 제목과 영상은 `release-notes.tsx`의 `lines`에 넣으며, 없으면 숫자만 나온다. 내용은 `src/app/updates.json`이며 각 버전 `latest.json`의 `notes`에서 업데이트 창의 안심 문장을 뺀 것이다. 맨 앞 버전이 `public/releases/latest.json`과 다르면 빌드가 실패한다. [업데이트 소식·알림 배너 스펙](../../docs/specs/2026-12-07-web-update-news-and-notice.md)

`messages.ts`의 `siteNotice`가 있으면 헤더 위에 알림 배너를 띄운다. 관리자는 `siteNotice`를 `null`로 바꿔 다시 배포해 배너를 내린다. 방문자가 오른쪽 X를 누르면 같은 사이트의 한국어·영어 페이지와 이미 열린 탭에서도 닫히고, 새 탭과 새로고침에도 닫힌 상태를 유지한다. 닫기 상태는 공지 ID별로 브라우저에 저장한다. 새 공지에는 새 ID를 쓰고 두 언어는 같은 ID를 쓴다. 저장 기록이 없는 브라우저 프로필이나 새 시크릿 세션에는 배너가 나온다. 저장소 사용이 차단되면 현재 페이지에서 닫을 수 있다. [배너 닫기 검증 기록](../../docs/archive/specs/2026-12-08-web-notice-dismissal.md)

## 검색 노출(SEO)

언어별 `title`·`description`에 `Claude Code`, `Codex`, 맥 포켓몬 데스크톱 펫 계열 검색어를 자연스럽게 넣는다. `/robots.txt`, `/sitemap.xml`(언어 대체 링크 포함), 언어별 `SoftwareApplication` JSON-LD를 정적 빌드에 포함한다. 사이트 주소는 `POKEAILDAY_SITE_URL`(기본 `https://pokeailday.com`, 2026-11-18 전환) 하나로 정한다. `www.pokeailday.com`은 Vercel에서 루트로 308 리디렉션한다. 설치된 앱의 업데이트 피드가 `https://pokeailday.vercel.app/releases/`를 쓰므로 vercel.app의 `/releases/`는 리디렉션 없이 계속 제공한다. vercel.app의 페이지 `/`·`/en/`도 리디렉션하지 않는다(2026-11-24). `pokeailday.com`이 차단된 네트워크에서도 다운로드 페이지가 열리게 하기 위해서다. 검색 대표 주소는 페이지 canonical(`pokeailday.com`)로 정한다. 근거는 [업데이트 예비 주소 스펙](../../docs/specs/2026-11-24-update-feed-fallback-host.md)에 있다. 검색 순위나 검색량은 보장하지 않으며, Search Console 등록과 sitemap 제출은 운영자가 직접 한다. Search Console 소유권 확인용 HTML 파일(`apps/web/public/google45102f6e2bb8ee5f.html`)은 인증 유지를 위해 삭제하지 않는다. 근거는 [웹 SEO 스펙](../../docs/specs/2026-11-15-web-seo.md)에 있다.

## 첫 방문과 모험 공유

한국어·영어 첫 화면에서 AI 작업으로 얻는 경험치와 진화, 야생 배틀과 포획을 소개한다. 무료 다운로드와 GitHub 예시 아래 버튼은 Mac에서 바로 내려받고 다른 기기에서는 운영체제 선택 칸으로 간다. 실제 플레이 링크는 기존 앱 영상으로, GitHub 펫 링크는 README 예시와 설정 안내로 이동한다. 가이드 링크는 헤더와 영상 설명에 있다.

## 웹 다운로드 지표

빌드 시 `NEXT_PUBLIC_POKEAILDAY_MIXPANEL_TOKEN`을 설정하면 Mixpanel로 `web_page_viewed`와 `download_clicked`를 보낸다. 언어와 시각을 기록하고, 클릭에는 버튼 위치도 기록한다. 같은 브라우저 탭의 이벤트는 세션 저장소의 무작위 ID로 연결한다. 쿠키와 IP 기반 위치 추정을 사용하지 않으며, 브라우저에서 추적 금지를 켜면 이벤트를 보내지 않는다.

Mixpanel Funnels에서 방문과 클릭을 순서대로 조회한다. GitHub 다운로드 수는 공개 DMG 첨부물의 `download_count`로 조회한다. 직접 링크 유입과 검증 다운로드도 이 수치에 들어갈 수 있으며, 첨부물을 교체하면 새 첨부물의 수치가 집계된다.

```sh
gh api repos/char-yb/PokeAIlday-downloads/releases/tags/v0.3.7 \
  --jq '.assets[] | select(.name == "pokeAIlday.dmg") | .download_count'
```

운영 배포 빌드는 `scripts/web-analytics.py`로 공개 웹 설정을 확인한다. 환경 변수 미지정 시 macOS Release와 같은 운영 프로젝트의 기존 설정을 사용한다. 운영 프로젝트가 다르거나 정적 번들에서 두 이벤트와 설정을 확인할 수 없으면 배포를 중단한다. 일반 개발 빌드는 설정 없이도 동작한다.

두 이벤트의 `acquisitionChannel`은 탭에서 처음 관측한 유입 분류(`github`, `search`, `other`, `direct_or_unknown`)다. 참조 주소의 호스트만 브라우저에서 분류한다. 원본 주소·검색어는 보관하거나 전송하지 않는다. 주소가 없거나 내부 이동으로 첫 관측이 시작되면 직접 방문과 미확인을 구분하지 않는다. 저장소가 차단되면 해당 페이지에서만 분류한다. GitHub 예시의 다운로드 클릭은 `placement=github_pet`이다. [변경 범위와 검증](../../docs/specs/2026-12-29-discovery-and-adventure-card.md)

운영 사이트 검증은 새 탭에서 `?qa=1`을 붙여 시작한다. 해당 탭의 방문과 클릭은 별도 세션 ID와 `traffic_type=qa`로 전송한다. 일반 방문은 `traffic_type=production`으로 전송한다. 운영 퍼널은 QA 세션을 제외한다.

설치 가이드의 **PokeAIlday 열기**는 설치 후 같은 탭에서 첫 실행을 시작하는 링크다. 분석 설정이 켜져 있으면 웹 이벤트에 사용한 무작위 ID를 앱에 전달한다. Finder에서 직접 실행할 수도 있다.
