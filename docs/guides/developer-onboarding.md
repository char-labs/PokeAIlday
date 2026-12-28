# 새 개발자를 위한 PokeAIlday 안내

기준일: 2026-11-09. 현재 코드와 저장소 문서를 기준으로 작성했다.
이 문서는 제품과 개발 흐름을 이해하기 위한 시작점이며, 기능별 세부 규칙은 연결된 문서를 따른다.

## 1. 어떤 앱인가

PokeAIlday는 AI 도구로 작업하는 동안 포켓몬이 성장하는 macOS 데스크톱 펫이다.
확인된 Claude Code·Codex 작업의 로컬 사용량을 경험치로 바꾼다.
토큰은 AI가 입력과 출력을 처리한 양을 나타내는 단위이며, 코드 품질이나 생산성 점수는 아니다.
포켓몬을 곁에 두는 것부터 수집·전투까지 각자 원하는 방식으로 즐기는 비공식·비상업 팬 프로젝트다.

## 2. 왜 만드는가

개발자가 AI와 작업한 뒤 포켓몬의 성장과 새로운 만남을 확인하는 경험을 제공한다.
작업 → 성장·야생 포켓몬 출현 → 변화 확인·플레이 → 다시 방문하는 흐름을 목표로 한다.
전투를 반드시 해야 하는 앱은 아니며, 데스크톱 펫과 함께하는 경험도 제품의 한 부분이다.
자세한 방향은 [제품 개요](../product/overview.md)와 [제품 가치 측정 명세](../specs/2026-11-09-product-value-metrics.md)에 있다.

## 3. 현재 사용 방법

1. macOS 14 이상에서 앱을 실행하고 이상해씨·파이리·꼬부기 중 첫 포켓몬을 확정한다.
2. 스타터 확정 뒤 시작이 확인된 Claude Code·Codex 작업의 토큰이 성장에 반영된다.
3. Claude Code·Codex의 작업 기록과 Claude Desktop 활성 상태에 펫이 반응한다. ChatGPT·Codex Desktop을 전면에 열어 두는 시간은 야생 조우에 반영한다.
4. 펫을 클릭해 파티, 야생 배틀, 가방, 라운지(프렌들리숍·PC·통신), 배지, 설정 화면을 연다.
5. 설정에서 로컬 백업을 내보내거나 불러올 수 있으며, 현재는 로그인과 서버가 필요 없다.

방향키와 숫자키로 선택하고 Enter/Space로 실행하며 Esc/B로 돌아간다.
게임 패널의 `?` 버튼에서 조작 안내를 볼 수 있다.
[조작 가이드](macos-controls.md)에는 과거 온라인 모드 설명도 남아 있으므로, 현재 출시 범위는 [로컬 싱글플레이 문서](../domain/local-single-player.md)를 우선 확인한다.

## 4. 앱 안에서 데이터가 흐르는 순서

1. 사용량 읽기: 로컬 CLI 기록의 토큰 수를 읽고, 이미 처리한 기록과 중복되는 값을 제외한다.
2. 성장 계산: 새 활동으로 경험치·레벨·진화·기술 학습과 야생 조우 진행을 계산한다.
3. 게임 실행: 전투·포획·도구 사용·구매·관장 도전은 현재 앱 안에서 처리한다.
4. 저장: 변경된 상태를 로컬 파일에 저장한 뒤 화면에 반영하며, 저장 실패 시 변경을 확정하지 않는다.
5. 표시: 저장된 결과를 대사와 애니메이션으로 보여주며, 재생 때문에 도구나 경험치를 다시 소비하지 않는다.

현재 저장 위치는 `~/Library/Application Support/PokeAIlday/local-v1/game.json`이다.
직전 정상본 백업을 유지하고, 사용자가 복원하기 전 원본도 별도로 보관한다.
기존 온라인 저장과 새 로컬 모험은 분리되어 있으며 자동 업로드·병합하지 않는다.
구체적인 코드 책임은 [macOS 실행 구조](../architecture/macos-runtime.md)를 참고한다.

## 5. 현재 어디까지 구현됐나

여기서 ‘현재 사용 가능’은 로컬 앱의 기능 범위를 뜻하며, 공개 배포 완료를 뜻하지 않는다.
‘기반 코드 있음’도 현재 앱에서 기능을 켜서 쓸 수 있다는 뜻은 아니다.

| 영역                                                                | 현재 상태                                     | 알아둘 점                                                                                       |
| ------------------------------------------------------------------- | --------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| 데스크톱 펫·첫 포켓몬 선택                                          | 현재 사용 가능                                | 로컬 프로필 한 개로 시작한다.                                                                   |
| Claude Code·Codex 작업 경험치                                       | 현재 사용 가능                                | 확인된 작업의 유효 토큰 증가분을 반영한다.                                                      |
| Antigravity·Gemini CLI·Copilot CLI·OpenCode·Cursor 작업 경험치·반응 | macOS·Windows, 다음 배포                      | 로컬 기록의 출력 토큰을 반영한다. Cursor는 응답 길이로 추정한다.                                |
| Claude Code·Codex 작업 반응                                         | 현재 사용 가능                                | 시작·완료·취소를 로컬에서 확인한다. 일반 ChatGPT·Claude 앱 대화는 감지하지 않는다.              |
| 성장·진화·기술 학습                                                 | 현재 사용 가능                                | CLI 경험치는 레벨이 오를수록 필요한 토큰이 늘어난다.                                            |
| 야생 조우·전투·포획                                                 | 현재 사용 가능                                | 파티는 6마리이며, 초과 포획 시 놓아주기를 선택한다.                                             |
| 관동 8관장·배지·상금                                                | 현재 사용 가능                                | 순차 도전과 최초 배지 획득 승리 상금을 지원한다.                                                |
| 가방·상점·회복·백업                                                 | 현재 사용 가능                                | 로컬 저장을 사용하며 온라인 저장을 자동으로 가져오지 않는다.                                    |
| 기술·특성·전투 연출                                                 | 구현 및 검증 기록 있음                        | 현재 기술 카탈로그 371개와 특성 75종의 처리 경로가 있다. 원작 전체와 완전히 같다는 뜻은 아니다. |
| 웹 랜딩 페이지                                                      | 소스·빌드 구성 있음                           | 한국어 페이지와 기본 제목·설명이 있다. 공개 운영 여부는 별도 확인한다.                          |
| API 서버·데이터베이스                                               | 기반 코드·테스트 있음                         | 현재 로컬 앱은 연결하지 않는다. 실제 운영 서버 준비와 새 온라인 설계 적용이 남아 있다.          |
| GitHub 로그인·세션·계정 저장                                        | 기반 코드 있음, 앱에서 비활성                 | 새 로컬 모험을 계정에 연결하는 방식과 충돌 처리는 후속 작업이다.                                |
| PvP                                                                 | 서버 전투·복구 기반 코드 있음, 앱에서 비활성  | 새 로컬 포켓몬 참가 방식과 사용자용 기록 목록을 출시 완료로 보지 않는다.                        |
| 앱 업데이트                                                         | Sparkle·서버 정책 기반 코드 있음, 기본 비활성 | 실제 서명·피드·배포 설정과 검증이 남아 있다.                                                    |
| 제품 분석                                                           | 측정 방향만 승인                              | GA/Mixpanel 수집은 구현하지 않았다.                                                             |

2026-11-09 [통합 검증 기록](../qa/2026-11-09-integrated-prepush.md)에는 macOS 773개 테스트, 앱 Debug 빌드와 웹 빌드 성공이 기록되어 있다.
이 안내문 작성 중 해당 테스트를 다시 실행한 것은 아니다.
원작과의 세부 차이는 [기술 지원](../domain/local-move-support.md), [특성 지원](../domain/local-ability-support.md), [프레임 비교 QA](../qa/2026-11-09-hgss-frame-parity.md)를 확인한다.

## 6. 저장소는 어떻게 나뉘나

앱·웹·서버를 하나의 저장소에서 관리하지만 각각 따로 빌드하고 배포한다.

| 경로                     | 역할                               | 주요 도구                                    |
| ------------------------ | ---------------------------------- | -------------------------------------------- |
| `apps/macos`             | 펫 화면·활동 추적·로컬 게임        | Swift, SwiftUI, Tuist, Xcode                 |
| `apps/web`               | 제품 소개 웹페이지                 | Next.js, React, TypeScript                   |
| `services/api`           | 계정·온라인 기능의 서버 기반       | Kotlin, JVM 25, Spring Boot, Spring Modulith |
| `packages/api-contracts` | 앱과 서버가 주고받는 형식          | OpenAPI                                      |
| `database/migrations`    | 데이터베이스 구조 변경 이력        | PostgreSQL, Flyway                           |
| `infra/railway`          | 서버 배포 설정                     | Railway                                      |
| `docs`                   | 제품 결정·규칙·설계·운영·검증 기록 | Markdown                                     |

앱에서는 `TokenUsageStore`가 진행 순서를, `TokenUsageTracking`이 사용량 읽기를 담당한다.
`TrainerGame`은 게임 상태와 규칙을, `LocalGameSaveStore`는 로컬 저장을, 화면 모듈은 표시와 입력을 맡는다.
서버에서는 HTTP 요청 처리, 사용 사례 실행, 게임 규칙, 데이터 저장 코드를 역할별로 나눈다.
전체 구조는 [모노레포](../architecture/monorepo.md), [서버와 동기화](../architecture/server-and-sync.md), [서버 플랫폼 결정](../adr/0001-server-platform.md)에 있다.

## 7. 개발을 시작하는 순서

먼저 루트 `AGENTS.md`와 작업 영역의 명세를 읽는다.
macOS 작업은 Xcode와 Tuist, 웹은 Node.js와 저장소가 지정한 pnpm, 서버는 JDK 25와 PostgreSQL 개발 환경이 필요하다.
앱의 로컬 싱글플레이만 확인할 때는 서버나 데이터베이스를 실행할 필요가 없다.

```sh
# 루트에서 사용 가능한 명령 확인
make help

# 웹·계약 도구 설치와 저장소 구조 확인
pnpm install
make layout-check

# 웹 확인
make web-build

# macOS 테스트
make macos-test
```

앱을 실행하려면 `apps/macos`에서 `tuist generate --no-open`을 실행한 뒤 생성된 `PokeAIlday.xcworkspace`를 Xcode로 열고 `PokeAIlday` 스킴을 실행한다. `PetPresentation` 모듈은 장면을 프레임마다 소프트웨어로 합성하므로 Debug에서도 `-O`로 컴파일한다(최적화 없이는 연출이 느려진다). 이 모듈을 단계 실행으로 디버깅할 때는 `Projects/Domains/Pet/Presentation/Project.swift`의 설정을 잠시 빼고 다시 생성한다.
현재 Makefile은 기본 Xcode 경로로 `/Applications/Xcode.app/Contents/Developer`를 사용한다.
도구 버전은 각 패키지 설정과 잠금 파일을 기준으로 맞춘다.

서버 작업 시에는 `.env.example`을 참고해 로컬 `.env`를 준비한다.
실제 비밀값은 Git에 넣지 않는다.

```sh
# 서버 개발이 필요할 때만 실행
docker compose up -d postgres
make contract-lint
make api-lint
make api-test
./services/api/gradlew -p services/api bootRun --args='--spring.profiles.active=local'
```

기능 변경은 관련 `docs/specs/` 확인 → 의도 승인 → `docs/plans/` 체크리스트 → 구현 → 관련 검사 → 현재 문서 갱신 순서로 진행한다.
완료된 계획은 과거 기록이므로 현재 코드와 최신 결정을 함께 확인한다.
검사는 변경 범위부터 실행하며, 전체 비 macOS 검사는 `make check`, macOS 검사는 `make macos-test`를 사용한다.
커밋·푸시·배포는 사용자가 명시적으로 요청한 경우에만 한다.

### 세이브 키와 DMG

Debug 빌드는 공개된 개발용 세이브 키를 쓰므로 오너의 도구나 키 없이 빌드할 수 있다. 오너 키로 봉인하는 빌드와 함께 쓸 때는 시험용 세이브를 사용한다. 배포용 DMG는 `apps/macos/scripts/build-dmg.sh`로 만들며, Git이 무시하는 오너 전용 `scripts/local-save-key.swift`가 필요하다. 서명과 공증 절차는 [배포 준비 기록](../operations/private-repository-preflight.md#developer-id-signing-and-notarization)에 있다.

### Debug 빌드 서명

Debug 빌드는 기본으로 ad hoc 서명된다. ad hoc 서명은 빌드마다 바뀌어서 키체인이 매번 접근을 다시 묻고("항상 허용" 없음), 로컬 네트워크 권한도 앱을 알아보지 못해 근처 교환·대전이 연결되지 않는다([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)). 내 Apple Development 인증서로 서명하려면 저장소 루트에 Git이 무시하는 `build/debug-signing.xcconfig`를 만든다(체크아웃·worktree마다 하나).

```
POKEAILDAY_DEBUG_CODE_SIGN_IDENTITY = Apple Development: <이름> (<인증서 ID>)
CODE_SIGN_STYLE = Manual
```

이름은 `security find-identity -v -p codesigning`에 나온 그대로 쓰고, `tuist generate --no-open` 뒤 다시 빌드한다. 파일이 없으면 ad hoc 서명 그대로 빌드된다. Release와 배포 DMG(`build-dmg.sh`)는 이 파일을 읽지 않는다. 터미널에서 실행 파일을 직접 띄운 앱은 터미널의 권한으로 로컬 네트워크를 쓸 수 있으므로, 권한 동작은 Finder·Xcode·`open`으로 띄운 앱으로 확인한다.

같은 Debug 번들 ID(`com.pokeailday.macos.debug`)로 빌드한 앱이 여러 개(다른 worktree, `build/DerivedData`, 임시 복사본) LaunchServices에 등록돼 있으면, mDNSResponder가 실행 중인 앱이 아닌 다른 등록의 `NSBonjourServices`로 서비스를 검사할 수 있다. 그 등록이 새 서비스(예: `_pokeailday-battle._tcp`)를 모르는 오래된 빌드이면 Bonjour가 `NoAuth(-65555)`로 거절하고, 앱은 로컬 네트워크 권한 안내를 보인다(2026-11-29). `log show --predicate 'process == "mDNSResponder" AND eventMessage CONTAINS "does not allow"'`로 확인하고, 쓰는 빌드 하나만 남기고 등록을 지운다. 파일은 지우지 않고 등록만 지우며, 지운 앱도 다시 열면 다시 등록된다.

등록을 정리해도 홈 폴더 안(기본 DerivedData, worktree의 `build/`)에서 띄운 Debug 앱은 다시 빌드한 뒤 계속 거절될 수 있다. mDNSResponder는 `_mdnsresponder` 계정으로 돌아 `~/Library`(700)와 홈 폴더(750) 안을 읽지 못한다. 번들이 바뀌면(`bundle 0x… node has changed`) 앱 기록을 다시 읽으려다 `afpAccessDenied`로 실패하고 `NSBonjourServices` 검사에서 거절한다. mDNSResponder 재시작으로는 풀리지 않는다(2026-11-29 확인). 모든 사용자가 읽을 수 있는 `/Users/Shared` 사본으로 띄우면 광고된다. 서명이 같아 키체인과 로컬 네트워크 권한도 유지된다. 근처 교환·대전을 확인할 때는 빌드한 뒤 다음으로 띄운다.

```
apps/macos/scripts/open-debug-app.sh [PokeAIlday.app]
```

```
apps/macos/scripts/unregister-stale-debug-apps.sh <남길 PokeAIlday.app> [--dry-run]
```

## 8. 장기 후속 작업

아래 체크박스는 후속 출시·연결 작업을 뜻한다.
기반 코드가 이미 있는 항목은 처음부터 다시 만드는 작업과 구분했다.

- [ ] 다국어 처리
  - [ ] 웹 다국어 처리와 언어 선택 기능
  - [ ] 앱 설정에서 English·한국어를 선택하는 기능과 컴포넌트
- [ ] 로깅·제품 분석 추가: GA 또는 Mixpanel 검토
  - 현재 승인된 앱 분석 방향은 Mixpanel 우선이다. GA 병행 도입은 별도 결정한다.
  - 첫 성장 확인·첫 전투 결과·재방문을 중심으로 필요한 행동만 수집한다.
  - 오류 기록과 제품 사용 분석은 목적과 수집 항목을 구분한다.
- [ ] 웹페이지 SEO 보강: 검색 결과에 필요한 정보와 검색 노출 설정 정리
  - 기본 제목·설명은 이미 있다. 추가 범위는 배포 URL과 다국어 구조에 맞춰 확정한다.
- [ ] 운영 서버 준비 및 실제 배포 환경 부하 테스트
  - 서버 기반과 로컬 부하 시험 기록은 이미 있다.
  - [기존 시험](../operations/load-tests/2026-11-06-pvp-capacity-after-fix.md)의 50~300명 구간은 기준을 충족했지만, 1,000명은 지연 기준을 초과했다.
  - 위 수치는 해당 로컬 조건의 결과이며 운영 서버 수용 인원을 보장하지 않는다.
- [ ] GitHub OAuth와 계정 동기화 연결
  - OAuth는 GitHub를 통해 로그인하는 방식이며, 로그인·세션·저장 기반 코드를 재사용할 수 있다.
  - 저장본 하나를 고르는 방식과 여러 기기의 진행을 합치는 방식 중 무엇을 쓸지 아직 정하지 않았다.
- [ ] 친구 추가·목록·닉네임·ID(GitHub Username) 검색
  - [ ] 친구 포켓몬을 보여줄지 결정
  - 포켓몬을 미리 볼 수 있으면 PvP의 흥미가 줄어들 수 있다는 우려가 있다.
- [ ] PvP 출시 연결
  - [ ] 로컬에서 키운 포켓몬의 참가와 앱 화면 연결
  - [ ] PvP 결과·기록 저장 범위 확정 및 연결
  - [ ] 사용자가 PvP 기록 목록을 조회하는 기능
  - 기존 서버 전투 상태·이벤트 저장과 사용자용 전적 목록은 구분한다.
- [ ] 자동 업데이트 또는 수동 업데이트 기능 활성화
  - 기존 업데이트 코드를 바탕으로 방식·서명·배포 피드를 준비하고 실제 설치를 검증한다.
- [ ] GitHub README 대표 펫 아이콘 추가
  - gitAnimals를 참고하되, 정적 아이콘인지 현재 펫 상태를 보여주는 기능인지 먼저 정한다.
- [ ] 길드·파티 기능
  - 목적과 범위는 아직 미정이다. 현재 게임의 6마리 파티와 별개의 소셜 기능인지도 확정해야 한다.
- [ ] 추적 가능한 LLM 도구 확대
  - [ ] Gemini/Antigravity, Grok/Cursor 등 후보의 실제 로컬 사용량 제공 여부 확인
  - [ ] Universal LLM 활동 추적 모듈 리팩토링
  - 모델과 실행 도구를 구분하고, 새 기록 형식을 추가할 때 공통 처리 코드를 반복 수정하는 일을 줄인다.

별도로 승인된 온라인 방향에는 포켓몬 교환도 포함된다.
교환의 첫 출시 범위와 순서는 [온라인 설계 초안](../specs/2026-11-09-online-services-design.md)에서 후속 결정한다.

## 9. 제약과 반드시 지킬 경계

### 저작권과 운영 방침

- 저작권·상표와 포함 자산의 권한 문제 때문에 현재 프로젝트는 Mac App Store에 등록하지 않는 방침이다.
- 같은 이유로 현재 팬 앱을 수익화하지 않는 방침이다.
- 이는 프로젝트의 운영 경계이며, 개별 권리자의 허락이나 법률 검토 없이 모든 경우의 법적 가능·불가능을 확정한 설명은 아니다.
- 비상업이거나 무료라는 이유만으로 포켓몬 이미지·명칭·상표의 배포 권한이 생기지는 않는다.
- 직접 작성한 코드의 MIT 라이선스는 상업적 재사용을 허용하지만, 제3자 포켓몬 자산에는 그 권한을 부여하지 않는다.

자산 출처와 아직 해결되지 않은 배포 권한은 [제3자 고지](../../THIRD_PARTY_NOTICES.md)를 확인한다.
앱스토어 외 DMG 배포에도 자산 권한 확인이 필요하며, 고지만 추가한다고 권한 문제가 해결되지는 않는다.

### 배포와 플랫폼

- 현재 대상은 macOS 14 이상이며 Windows·Linux·모바일 앱을 제공하지 않는다.
- 개발용 DMG는 공개 배포 가능한 서명·공증 완료본이 아니다.
- 공개 배포 전 자산 권한, Developer ID 서명·Apple 공증, 포함 라이선스 고지를 준비해야 한다.
- 앱 빌드 성공, DMG 생성, 실제 설치 검증, 공개 배포 승인은 각각 별개의 단계다.

### 개인정보와 사용량 추적

- 프롬프트·응답·소스 코드·원시 CLI 로그를 수집 서버나 분석 도구에 보내지 않는다.
- 현재 로컬 모드는 게임 상태와 활동을 서버에 전송하지 않는다.
- Claude Desktop·ChatGPT 앱의 실제 대화 토큰을 자동으로 측정하지 않는다.
- 도구가 사용량을 로컬에 남기지 않거나 기록 형식을 바꾸면 추적이 제한되거나 수정이 필요할 수 있다.
- 분석 추가 시에도 원시 로그·세이브 전문·인증값을 보내지 않으며, 외부 수집의 세부 범위는 구현 전에 확정한다.

### 게임과 온라인 연결

- 로컬 저장은 사용자가 편집할 수 있으므로 성장 기록의 진위나 경쟁 순위의 공정성을 보장하지 않는다.
- 향후 온라인은 로컬 포켓몬을 사용하는 캐주얼 PvP·교환 방향이며, 싱글플레이 규칙은 앱이 계속 담당한다.
- 원작 전체 규칙·모든 애니메이션·화면·소리가 완전히 같다는 주장을 하지 않는다.
- 동기화 충돌, 오래된 백업 복원, 두 기기의 동시 소비는 후속 설계가 필요하며 기존 저장을 조용히 덮어쓰면 안 된다.

## 10. 작업 전에 다시 볼 문서

- 현재 제품: [제품 개요](../product/overview.md), [로컬 싱글플레이](../domain/local-single-player.md)
- 책임과 미정 사항: [클라이언트·서버 책임](../specs/2026-11-09-client-server-responsibilities.md), [온라인 설계 초안](../specs/2026-11-09-online-services-design.md), [ADR-0002](../adr/0002-local-game-and-online-services.md)
- 분석·배포: [제품 지표](../specs/2026-11-09-product-value-metrics.md), [업데이트 운영](../operations/app-updates.md), [공개 전 후속 작업](../plans/2026-11-04-prepublication-follow-ups.md)
- 개발 절차: [SDD 절차](../operations/sdd-pilot.md), [전체 문서 목록](../README.md)
