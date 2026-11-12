# PokeAIlday web

## Platform

web

## Product

한국어 우선 개발자 대상 macOS 팬 펫 소개. 확인된 Claude Code·Codex 작업에 펫이 반응하고 그 작업의 유효 토큰으로 성장한다. 원본 대화·코드·로그를 업로드하지 않으며 계정·게임 상태·활동 크레딧 동기화는 존재한다.

## Confirmed brief

사용자는 PokéRogue와 https://zamarrowski.github.io/claudemon/ 의 도트 게임 감성을 요청했다. TokenPet은 안티 레퍼런스. 왼쪽 홈 로고·소개·가이드, 오른쪽 DMG 다운로드 동선. 일반 다크 SaaS 구성은 거부되었다. 포켓몬·회복·볼 에셋 활용을 명시적으로 허용했다.

## Stack and boundaries

Next.js 정적 빌드의 한국어와 영어 다운로드 버튼은 기본으로 `PokeAIlday-downloads`의 v0.1.0 DMG에 직접 연결된다. 설치 파일은 macOS 14 이상과 Apple Silicon 및 Intel을 지원한다. 빌드 환경에서 `POKEAILDAY_DMG_URL`로 주소를 바꿀 수 있고, 빈 값으로 지정하면 공개 준비 상태를 표시한다. 실제 제품 화면이 아닌 조합 장면은 콘셉트로 표시한다.

공개 소스 스냅샷의 웹 빌드는 프로젝트가 제작한 배포용 픽셀 아트를 사용한다.

## Website languages

기본 URL `/`은 한국어, `/en/`은 영어다. 헤더 맨 오른쪽 다운로드 버튼 왼쪽의 `Language` 버튼을 누르면 `한국어`, `English` 목록이 펼쳐진다. 목록의 언어 링크로 전환하며 새로고침해도 URL의 언어를 유지한다. 브라우저 언어 감지·자동 리다이렉트는 하지 않는다. 본문, 미리보기, 다운로드 메뉴, 접근성 문구와 문서 메타데이터를 함께 번역한다. macOS 앱 언어 설정에는 영향을 주지 않는다.

언어 메뉴 버튼은 한국어 페이지에서 `언어`, 영어 페이지에서 `Language`로 표시한다.
