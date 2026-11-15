# Change spec: 서버 없는 앱 안 원클릭 업데이트(Sparkle)

Status: Verified — 2026-11-15 사용자가 공개 v0.1.7(build 9) 앱에서 업데이트 버튼으로 v0.1.8(build 10)을 설치했다. 설치된 `~/Applications/PokeAIlday.app`은 0.1.8(10)·`Notarized Developer ID`이고, Sparkle 다운로드·설치 캐시는 비어 있으며 이전 앱 번들은 남지 않았다.
Owner: char-yb
Approval: 2026-11-15 사용자 요청("기존 사용자가 업데이트하는 가장 간단한 방법")과 선택: Sparkle을 v0.1.7에 바로 포함, 서명 개인키는 사용자 Mac 키체인에만 보관.
Current contract: [앱 업데이트 운영](../operations/app-updates.md), [macOS 개인정보 안내](../operations/macos-privacy.md)
Supersedes: [버전 안내 spec](2026-11-13-app-version-notice.md)의 Non-goal "앱 안에서 내려받기·설치, Sparkle 활성화"

## Change and acceptance

- 웹 정적 피드 `latest.json`에 선택 항목 `artifact`(`url`, `bytes`, `sha256`, `edSignature`)를 둔다. 값이 있으면 앱의 업데이트 창은 "다운로드 페이지 열기" 대신 **업데이트** 버튼을 보여 주고, 누르면 Sparkle이 DMG를 받아 검증·설치하고 앱을 다시 연다. 값이 없으면 지금처럼 다운로드 페이지를 연다.
- Sparkle은 서명된 정적 appcast `https://pokeailday.vercel.app/releases/appcast.xml`을 읽는다. 앱은 appcast 항목의 build, URL, 길이, EdDSA 서명, `pokeailday:sha256`이 `latest.json`의 값과 모두 같을 때만 설치한다(기존 `SparkleUpdateEngine` 검증).
- 설치 전에 게임 상태를 저장하는 기존 준비 절차를 그대로 쓴다. 자동 확인·자동 설치·시스템 프로파일링은 끈 채로 둔다.
- 업데이트 창은 빌드 번호 대신 "현재 버전 → 새 버전"을 보여 준다.
- v0.1.0~v0.1.7(build 8)에는 Sparkle 설정이나 로컬 모드 연결이 없으므로 이번 한 번은 DMG로 덮어써야 한다. v0.1.7부터 다음 버전은 앱 안에서 업데이트한다.

Non-goals: 필수 업데이트 정책, 서버 API 정책, 델타 업데이트, 자동 설치.

## Constraints and open decisions

- 서명 개인키는 릴리스하는 Mac의 키체인에만 둔다. 저장소, 웹, 앱에는 공개키만 넣는다. 키를 잃으면 이 키로 서명된 앱은 다음 업데이트를 앱 안에서 받을 수 없다.
- 허용 아카이브 호스트는 `github.com`(공개 다운로드 저장소의 릴리스)다.
- 업데이트 버튼을 누르면 appcast와 DMG를 받는 요청이 생긴다. Sparkle은 User-Agent에 앱·Sparkle 버전을 담는다. 쿼리·계정·분석 ID는 보내지 않는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `StaticReleaseFeedTests.signedArtifactBecomesAnInstallableRelease`(artifact가 설치 가능한 릴리스가 되고 artifact 없는 피드는 설치 검증에서 거부), AppUpdates 14개 테스트.
- Verification scope/date and skipped checks: 2026-11-15. build 7로 만든 로컬 앱(ad-hoc 서명)에서 게시된 appcast로 업데이트 버튼을 눌러, 공증된 v0.1.7(build 8)로 교체되고 다시 실행되는 것을 확인했다(`spctl` accepted, Notarized Developer ID). 이 확인 중 로컬 전용 모드에서 업데이트 확인이 연결되지 않은 문제를 찾아 고쳤다. 게시된 v0.1.7 build 8에는 이 수정이 없어 같은 날 build 9로 교체했고, 수정 코드로 만든 build 8 테스트 앱이 공개 피드로 build 9로 교체·재실행되는 것도 확인했다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [앱 업데이트 운영](../operations/app-updates.md), [macOS 개인정보 안내](../operations/macos-privacy.md).
- Unresolved follow-ups and their active destination: v0.1.7→다음 버전의 실제 앱 안 업데이트 확인.
