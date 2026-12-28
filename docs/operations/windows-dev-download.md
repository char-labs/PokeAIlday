# Windows 개발 빌드 내려받기 (dev.pokeailday.com)

링크를 아는 사람만 Windows 시험판과 웹 변경을 미리 보는 페이지다. 별도 접근 보호는 두지 않고, 검색에서만 뺀다(사용자 결정 2026-12-21).

## 구성

- 페이지: 운영 사이트와 같은 웹(`apps/web`)의 정적 빌드를 Cloudflare Worker `pokeailday-dev-download`의 정적 파일로 올린다(2026-12-24 사용자 요청으로 별도 안내 페이지를 대체). 설정은 `apps/windows/dev-download/wrangler.jsonc`다. DNS 레코드와 인증서는 Cloudflare가 커스텀 도메인과 함께 만든다.
- 받기 링크: macOS는 정식 DMG(`releaseDmgUrl`), Windows는 시험판 실행 파일(`releaseWindowsX64Url`, `releaseWindowsArmUrl`). 모두 `apps/web/src/app/landing-page.tsx`에 있다. 웹 분석 토큰은 넣지 않는다.
- 검색 차단: 모든 응답에 `X-Robots-Tag: noindex, nofollow`를 붙인다. canonical은 운영 주소다.
- 빌드: `make windows-dev-dist`가 `pokeailday.exe`와 `pokeailday.exe.sha256`을 `apps/windows/target/dev-download/` 아래 `x86_64/`와 `aarch64/`에 각각 만든다. cargo 프로필 `dev-dist`는 release 최적화에 `debug-assertions`만 켠 것이라 분석이 디버그 Mixpanel 토큰과 `environment: development`를 쓴다. `debug_assertions`를 읽는 게임 코드는 없다. 빌드할 때 `POKEAILDAY_MIXPANEL_TOKEN_DEBUG`가 없으면 멈춘다. 토큰 없이 올릴 때는 `NO_ANALYTICS=1`을 붙인다. GitHub 프로필 펫의 연결 기능은 `POKEAILDAY_GITHUB_APP_CLIENT_ID`도 환경 변수로 넣어야 켜지고, 없으면 **GIF로 저장**만 보인다. 두 값 모두 Git에 넣지 않는다.
- 다운로드는 `pokeailday.exe` 하나다. `scripts/bundle.py`가 준비된 그림·글꼴·데이터 목록을 만들고 `bundled` 빌드가 파일을 내장한다. 압축 해제나 설치가 필요 없다. `dist/`는 VM 개발용이며 그대로 올리지 않는다.

- 공개 범위: Windows 시험판 받기와 다운로드 메뉴는 이 페이지와 운영 사이트(`pokeailday.com`)에 모두 나온다(사용자가 직접 써 본 뒤 결정, 2026-12-28). 새 시험판은 이 페이지에서 먼저 확인하고 운영에 배포한다.

## 배포 빌드 (`make windows-dist`)

1.0.0부터 공개하는 실행 파일은 `make windows-dist`로 만든다. release 프로필이라 분석이 운영 프로젝트와 `environment: production`을 쓴다. `POKEAILDAY_MIXPANEL_TOKEN_RELEASE`와 `POKEAILDAY_GITHUB_APP_CLIENT_ID`를 환경 변수로 넣는다. 값이 없거나, 토큰이 `scripts/release_analytics.py`의 운영 프로젝트와 다르거나, 실행 파일에 빌드 PC의 홈 경로가 남으면 멈춘다. 결과는 `apps/windows/target/release-download/`의 `pokeailday-x64.exe`, `pokeailday-arm64.exe`와 각 `.sha256`이다. 이름이 달라 한 릴리스에 함께 올릴 수 있다.

## 올리기

1. `make windows-check`가 통과한 커밋에서 `make windows-dev-dist`.
2. 두 파일의 이름이 같으므로 `char-labs/PokeAIlday-downloads`에 아키텍처별 사전 릴리스를 만든다. `windows-v<버전>-dev.<번호>-x64`에는 x86_64, `windows-v<버전>-dev.<번호>-arm64`에는 aarch64의 실행 파일과 체크섬을 올린다. Latest로 표시하지 않는다.
3. `releaseWindowsX64Url`과 `releaseWindowsArmUrl`을 각각 공개된 실행 파일 주소와 대조하고 `make web-build`를 돌린다. 이어서 `printf '/*\n  X-Robots-Tag: noindex, nofollow\n' > apps/web/out/_headers`를 실행하고 `npx wrangler deploy -c apps/windows/dev-download/wrangler.jsonc`로 올린다. `_headers`는 `out/`에만 둔다. `public/`에 넣으면 운영 빌드에도 들어간다.
4. `curl -I https://dev.pokeailday.com/`로 200과 `x-robots-tag`, 두 링크에서 각각 받은 실행 파일의 SHA-256이 `.sha256`과 같은지 확인한다.

## 한계

- 코드 서명이 없다. 첫 실행에 SmartScreen 경고가 뜨고 S 모드 PC에서는 실행되지 않는다(페이지에 안내).
- `soak.ps1` 측정 전에 올린 빌드는 페이지 빌드 표기 옆이나 QA 기록에 "Windows 측정 남음"을 적는다.

## 올린 빌드

- 2026-12-24 `windows-v0.1.0-dev.1`: macOS 0.4.6까지 반영, 분석 없음(`NO_ANALYTICS=1`), GitHub 프로필 펫 연결 가능. Windows 측정 남음.
- 2026-12-28 `windows-v0.1.0-dev.2` [x64](https://github.com/char-labs/PokeAIlday-downloads/releases/tag/windows-v0.1.0-dev.2-x64)·[ARM64](https://github.com/char-labs/PokeAIlday-downloads/releases/tag/windows-v0.1.0-dev.2-arm64) 단일 EXE. 분석 없음, GitHub 프로필 펫 연결용 설정 포함. [VM 검사와 제약](../specs/2026-12-27-windows-single-exe.md). 개발 Worker 버전 `0d5ffdec-f32a-4652-b62f-3c5e3c78c345`. 한국어·영어 6개 경로에서 링크와 검색 차단 헤더, 두 공개 파일의 이름과 SHA-256을 확인했다.
