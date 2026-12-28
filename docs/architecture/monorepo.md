# 모노레포 구조

게임 규칙의 책임은 [클라이언트·서버 명세](../specs/2026-11-09-client-server-responsibilities.md)를 따른다. 싱글플레이는 앱, 계정·온라인 상호작용·클라우드 저장은 서버가 담당하며 배포/빌드 경계를 유지한다. [선택형 온라인 기능](../specs/2026-12-23-offline-first-services.md)은 충돌한 저장본 두 개를 백업한 뒤 하나를 선택한다. 서버 중단은 로컬 모험이나 GitHub 직접 게시를 막지 않는다.

모노레포의 목적은 앱·웹·서버의 출시 흐름과 문서를 한 저장소에서 추적하되, 서로의 빌드와 배포를 불필요하게 묶지 않는 것이다.

```text
apps/macos       네이티브 Swift/Tuist 앱
apps/windows     네이티브 Rust/Win32 앱(1차 구현 중)
apps/web         정적 Next.js 랜딩과 README 편집기
services/api     Spring Boot Kotlin API
packages/api-contracts
database/migrations
infra/arm
```

- `apps/macos`는 기존 Swift 도메인 모듈 경계를 보존한다.
  상태·표시 책임과 캐시/스캔 수명은 [macOS 실행 구조](macos-runtime.md)를 따른다.
- macOS 앱은 사용자별 파일 잠금으로 한 프로세스만 펫·토큰 감시를 시작한다. 앱 복사본·직접 실행도
  같은 잠금 경로를 사용한다. 중복 실행은 기존 펫 표시 요청 후 종료한다. 잠금과 기존 펫 표시 요청은
  번들 ID별이다. Debug 빌드는 번들 ID `com.pokeailday.macos.debug`("PokeAIlday Debug")인 별도 앱이라
  설치판과 함께 실행되고, 세이브(`Application Support/com.pokeailday.macos.debug`)와 설정도 따로 쓴다
  (2026-11-28, 한 Mac에서 교환·배틀 확인용).
  [단일 실행 정책](../archive/specs/2026-11-05-single-app-instance.md)을 따른다.
- `apps/windows`는 Rust와 Win32 API로 만든 별도 앱이다. 게임 규칙의 정본은 macOS Swift 코드이고, Windows는 [1차 명세](../specs/2026-12-06-windows-app.md)의 범위만 같은 규칙으로 다시 구현한다. 메모리·CPU·배터리 효율이 기능보다 우선한다. 언어 결정과 macOS 전환 검토는 [ADR-0003](../adr/0003-windows-app-language.md)을 따른다.
- `apps/web`은 Vercel에 독립 배포한다. 선택형 웹 로그인을 켤 때만 같은 출처의 HTTPS에서 `/v1` API를 연결한다. [계정과 동기화 계약](server-and-sync.md)을 따른다.
- `services/api`는 로컬 ARM 환경에서 별도 실행해 검증한다.
- `packages/api-contracts`의 OpenAPI가 Swift·웹·서버 통신의 유일한 계약이다.
- `database/migrations`는 Flyway PostgreSQL SQL만 둔다. 초기 개발 스키마는 새 데이터베이스용 단일 V1 기준선이며, 첫 운영 배포 뒤에는 기존 migration을 수정하지 않고 새 버전을 추가한다.
- 루트 CI는 변경 경로로 macOS, web, API, DB 검증을 선택 실행한다.
