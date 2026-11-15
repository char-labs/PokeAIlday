# Change spec: 앱 버전 표시와 업데이트 후 바뀐 점 안내

Status: Verified — 2026-11-15 실제 앱을 0.1.7(9)에서 0.1.8(10)로 업데이트한 뒤 `app-version-notice-last-seen-v1`이 `0.1.8`로 기록됐다(안내의 확인 버튼에서만 저장하는 값).
Owner: char-yb
Approval: 2026-11-13 사용자가 "업데이트 후 바뀐 점 1회 안내 + 버전 표기" 범위의 spec 작성과 당일 구현을 요청했다. 같은 날 "서버 리소스는 지금 없다고 가정해야 한다"고 지시했다. 이어서 웹(Vercel) 정적 `latest.json`으로 앱 안 새 버전 확인을 진행하도록 승인했다("이처럼 진행해줘").
Current contract: [macOS 조작 가이드](../guides/macos-controls.md) · [앱 업데이트 운영](../operations/app-updates.md)

## Change and acceptance

문제: 0.1.0 → 0.1.1처럼 버전이 바뀌어도 앱 안에서 사용자가 알 방법이 없다. 관측한 현재 동작은 이렇다. `Project.swift`의 `POKEAILDAY_UPDATES_ENABLED = NO`, 피드 URL은 비어 있고 API 주소는 자리표시자(`https://api.pokeailday.example`)다. 업데이트 확인은 실패해도 조용히 넘어가고, 계정 메뉴에도 버전이 보이지 않는다.

변경:

1. **바뀐 점 안내(1회).** 앱 번들에 버전별 바뀐 점 문구(한국어 원문 + 영어 번역)를 넣는다. 앱이 이전에 확인한 버전보다 높은 버전으로 실행되고 그 버전의 문구가 있으면, 다음에 게임 패널을 열 때 HGSS 종이 패널로 "새로워진 점"을 보여 준다. 확인(Enter/Space/Esc/클릭)하면 현재 버전을 기록하고 다시 보여 주지 않는다.
2. **버전 표기.** 로컬 계정 메뉴에 `버전 0.1.1` 형식으로 현재 앱 버전을 표시한다.
3. **새 버전 확인(정적 피드).** 웹이 `https://pokeailday.vercel.app/releases/latest.json`(`apps/web/public/releases/latest.json`)을 정적 파일로 배포한다. 앱은 Info 키 `PokeAIldayReleaseFeedURL`이 있으면 서버 API 대신 이 파일을 확인한다. 피드의 build가 현재 build보다 크면 기존 업데이트 패널에 새 버전, 빌드, 언어별 노트를 보여 주고 **다운로드 페이지 열기** 버튼으로 웹 다운로드 섹션을 연다. 자동 다운로드·설치는 하지 않는다.

판정 규칙(`AppVersionNotice`):

- 기록된 버전이 없고 모험(포켓몬)도 없음 → 새 설치. 안내 없이 현재 버전만 기록한다.
- 기록된 버전이 없지만 모험이 있음 → 기록 기능이 없던 0.1.0에서 올라온 것으로 보고 0.1.0을 기준으로 비교한다.
- 현재 버전이 기준보다 높고 문구가 있음 → 안내한다. 문구가 없음 → 안내 없이 기록한다.
- 같거나 낮은 버전(재설치·다운그레이드) → 아무것도 하지 않는다.
- 버전 비교는 점으로 나눈 숫자 비교다(`0.1.10` > `0.1.9`). 숫자가 아닌 부분은 0으로 본다.

Acceptance:

- 0.1.0 세이브가 있는 상태에서 0.1.1을 처음 열면 안내가 한 번 보이고, 확인 후 다시 열면 보이지 않는다.
- 새로 설치한 사용자에게는 스타터 선택 전후 모두 안내가 보이지 않는다.
- 배틀 화면(`usesBattleCanvas`)과 업데이트 패널이 우선한다. 안내는 그 화면이 끝난 뒤 열린 패널에서 보인다.
- 언어 설정(한국어/영어)에 맞는 문구가 나온다.
- 1·2는 네트워크 요청을 추가하지 않는다.
- 3은 쿼리·헤더·쿠키 없이 피드 GET 한 번만 한다(앱 시작, 패널 열기, 15분 캐시, 실패 시 기존 재시도 대기). 실패하면 조용히 넘어가고 게임은 막지 않는다.
- 피드 검증: HTTPS, 숫자 점 버전, 양수 build, 다운로드 페이지가 피드와 같은 호스트의 HTTPS URL, 노트 500자 이하. 하나라도 어긋나면 응답을 쓰지 않는다.
- 피드 build가 현재 이하이면 "최신 버전"으로 본다. **나중에**로 닫은 build는 앱을 다시 실행하기 전까지 자동으로 다시 띄우지 않는다(기존 동작).
- 노트는 앱 언어(ko/en)를 따르고, 없으면 영어, 그것도 없으면 빈 문자열이다.

Non-goals: 앱 안에서 내려받기·설치, Sparkle 활성화([2026-11-15 spec](2026-11-15-sparkle-static-updates.md)이 대체), 서버 정책 변경, 릴리스용 `MARKETING_VERSION` 올리기(릴리스 작업에서 한다).

## Constraints and open decisions

- 개인정보: 마지막으로 확인한 버전 문자열만 `UserDefaults`에 로컬 저장한다.
- 0.1.0 사용자에게는 앱 안에서 0.1.1을 알릴 수 없다. GitHub Release와 웹 다운로드 페이지로 알린다.
- **결정됨: 앱 안 새 버전 확인은 웹 정적 피드로 한다.** GitHub Releases API는 저장소가 비공개라 쓸 수 없다. 로컬 전용 앱에 외부 요청이 하나 생기며, 식별자는 보내지 않지만 Vercel이 일반 웹 요청처럼 IP·User-Agent를 받을 수 있다. [macOS 개인정보 안내](../operations/macos-privacy.md)에 적는다. 자동 설치(Sparkle)는 Developer ID 서명·공증 이후 [운영 문서](../operations/app-updates.md) 절차를 따른다.
- 릴리스 순서: DMG를 공개 다운로드 저장소에 올리고 웹 다운로드 링크를 바꾼 **뒤에** `latest.json`의 version·build·notes를 올린다. 앱의 `CURRENT_PROJECT_VERSION`은 릴리스마다 증가해야 한다.
- 0.1.1 문구는 v0.1.0 이후 macOS 커밋을 요약한 초안이다. 릴리스 전에 실제 포함 범위와 맞는지 확인한다.

## Evidence and completion

- Targeted checks and acceptance evidence: `AppVersionNoticeTests` 7개(새 설치 기록, 0.1.0 미기록 세이브 → 안내, 확인 후 재표시 없음, 문구 없는 버전 조용히 기록, 다운그레이드 무시, 숫자 비교, 0.1.1 문구 존재). `LocalizationTests`로 새 문구의 영어 번역과 placeholder 일치 확인. `HGSSVisualAuditTests.localizedScreensRenderOffscreen`이 `docs/generated/hgss-audit/{ko,en}-version-notice.png`를 렌더(512×384 안에 4줄 모두 표시).
- Verification scope/date and skipped checks: 2026-11-13 PetDomain 352개, PetPresentation 484개 통과. 이후 안내 목록에서 `ScrollView`를 뺀 변경은 `HGSSVisualAuditTests` 16개로 다시 확인했다. 정적 피드 추가 후 `StaticReleaseFeedTests` 5개(새 build 안내·언어별 노트와 페이지, 같은/낮은 build는 최신, 다른 호스트·HTTP 페이지 거부, 잘못된 버전·build·긴 노트 거부, 저장소의 `latest.json` 파싱)를 포함한 AppUpdates 13개, PetDomain 352개, `HGSSVisualAuditTests` 16개(`app-update-download-page.png`), 앱 빌드, `make web-build`(`out/releases/latest.json` 생성)가 통과했다. 오프스크린 렌더러는 업데이트 패널의 노트 `ScrollView`를 그리지 못한다(기존 한계). 실제 앱에서 0.1.0 세이브 → `MARKETING_VERSION=0.1.1` 빌드로 실행하는 업그레이드 경로와 계정 화면 버전 표기는 화면으로 확인하지 않았다(릴리스 빌드에서 확인).
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 조작 가이드 · 앱 업데이트](../guides/macos-controls.md), [앱 업데이트 운영](../operations/app-updates.md), [macOS 개인정보 안내](../operations/macos-privacy.md).
- Unresolved follow-ups and their active destination: 서명·공증 후 Sparkle 자동 설치 전환([앱 업데이트 운영](../operations/app-updates.md)).
