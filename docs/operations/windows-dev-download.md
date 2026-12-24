# Windows 개발 빌드 내려받기 (dev.pokeailday.com)

링크를 아는 사람만 Windows 시험판과 웹 변경을 미리 보는 페이지다. 별도 접근 보호는 두지 않고, 검색에서만 뺀다(사용자 결정 2026-12-21).

## 구성

- 페이지: 운영 사이트와 같은 웹(`apps/web`)의 정적 빌드를 Cloudflare Worker `pokeailday-dev-download`의 정적 파일로 올린다(2026-12-24 사용자 요청으로 별도 안내 페이지를 대체). 설정은 `apps/windows/dev-download/wrangler.jsonc`다. DNS 레코드와 인증서는 Cloudflare가 커스텀 도메인과 함께 만든다.
- 받기 링크: macOS는 정식 DMG(`releaseDmgUrl`), Windows는 시험판 zip(`releaseWindowsX64Url`, `releaseWindowsArmUrl`). 모두 `apps/web/src/app/landing-page.tsx`에 있다. 웹 분석 토큰은 넣지 않는다.
- 검색 차단: 모든 응답에 `X-Robots-Tag: noindex, nofollow`를 붙인다. canonical은 운영 주소다.
- 빌드: `make windows-dev-dist`가 x64·ARM64 zip과 `.sha256`을 `apps/windows/target/dev-download/`에 만든다. cargo 프로필 `dev-dist`는 release 최적화에 `debug-assertions`만 켠 것이라 분석이 디버그 Mixpanel 토큰과 `environment: development`를 쓴다. `debug_assertions`를 읽는 게임 코드는 없다. 빌드할 때 `POKEAILDAY_MIXPANEL_TOKEN_DEBUG`가 없으면 멈춘다. 토큰 없이 올릴 때는 `NO_ANALYTICS=1`을 붙인다. GitHub 프로필 펫의 연결 기능은 `POKEAILDAY_GITHUB_APP_CLIENT_ID`도 환경 변수로 넣어야 켜지고, 없으면 **GIF로 저장**만 보인다. 두 값 모두 Git에 넣지 않는다.
- zip에는 `pokeailday.exe`와 그림·글꼴 폴더가 들어가고 `soak.ps1`은 빠진다.

- 공개 범위: Windows 테스트가 끝날 때까지 Windows 받기와 다운로드 메뉴는 이 페이지에만 올린다. 운영 사이트(`pokeailday.com`)에는 배포하지 않는다(사용자 결정 2026-12-25).

## 올리기

1. `make windows-check`가 통과한 커밋에서 `make windows-dev-dist`.
2. zip을 호스팅한다. Workers 정적 파일은 한 파일당 25 MiB까지라 zip은 `char-labs/PokeAIlday-downloads`의 사전 릴리스(`windows-v<버전>-dev.<번호>`)에 `.sha256`과 함께 올린다. Latest로 표시하지 않는다.
3. `releaseWindowsX64Url`과 `releaseWindowsArmUrl`을 새 zip으로 바꾸고 `make web-build`를 돌린다. 이어서 `printf '/*\n  X-Robots-Tag: noindex, nofollow\n' > apps/web/out/_headers`를 실행하고 `npx wrangler deploy -c apps/windows/dev-download/wrangler.jsonc`로 올린다. `_headers`는 `out/`에만 둔다. `public/`에 넣으면 운영 빌드에도 들어간다.
4. `curl -I https://dev.pokeailday.com/`로 200과 `x-robots-tag`, 받은 zip의 SHA-256이 `.sha256`과 같은지 확인한다.

## 한계

- 코드 서명이 없다. 첫 실행에 SmartScreen 경고가 뜨고 S 모드 PC에서는 실행되지 않는다(페이지에 안내).
- `soak.ps1` 측정 전에 올린 빌드는 페이지 빌드 표기 옆이나 QA 기록에 "Windows 측정 남음"을 적는다.

## 올린 빌드

- 2026-12-24 `windows-v0.1.0-dev.1`: macOS 0.4.6까지 반영, 분석 없음(`NO_ANALYTICS=1`), GitHub 프로필 펫 연결 가능. Windows 측정 남음.
