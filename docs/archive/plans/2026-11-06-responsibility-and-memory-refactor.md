> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/architecture/macos-runtime.md](../../architecture/macos-runtime.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 책임 분리·메모리 안정화 구현 계획

**Goal:** 기존 게임·저장·표시 동작을 유지하며 책임 혼합, 중복 코드와 자원 누적을 줄인다.
**Architecture:** 기존 Swift 모듈 안에서 구체적인 책임을 분리한다. 서버는 기존 CLOSED 모듈과 트랜잭션을 유지한다.
**Tech stack:** Swift, AppKit/SwiftUI, Foundation/ImageIO, Swift Testing, Kotlin/Spring, Tuist/Make.
**Spec:** [승인 설계](../specs/2026-11-06-responsibility-and-memory-refactor.md).

## 제약과 검토 초점

- 기존 온보딩 미커밋 작업을 보존한다. 구현 중 커밋·푸시·배포하지 않는다. 검증 후 사용자가 요청한 커밋·푸시는 후속 전달 작업으로 수행한다.
- 새 의존성, 표시/게임 규칙, API·저장 형식 변경은 없다.
- 느린 스캔 중 재요청, 취소 후 전달, 중복·잘린 로그, 캐시 퇴출 후 재로드를 검증한다.
- 기존 Reduce Motion, 키보드 취소, 저장 복원 및 서버 명령 순서를 보존한다.
- 줄 수는 작업 시작 시점의 working tree와 비교하고 production/test를 분리한다.

## 실행 체크리스트

### 1. 로그 스캔 수명
- [x] `TokenUsageTracking/Sources/TokenUsageScan.swift`와 대응 테스트: 느린 read 중 두 번째 요청 거절, 취소된 결과 전달 금지, 종료 후 재요청 허용을 먼저 실패로 확인한다.
- [x] `TokenUsageStore.refresh()`를 단일 소유 스캔으로 연결하고 업데이트 준비·객체 해제 시 취소한다. epoch 입력은 요청 시점에 캡처한다.
- [x] `TokenUsageTracking` 테스트 및 앱 빌드를 확인한다.

### 2. 이미지 로딩과 캐시
- [x] 기존 전투/관장 fixture와 타이밍 테스트로 공통 `SpriteAnimation` 디코더를 추출한다.
- [x] 일반 스프라이트 캐시를 native `NSCache`로 교체하고 잘린 CGImage가 큰 원본을 유지하지 않도록 독립 비트맵을 만든다.
- [x] 반복 로드, 프레임 시간, 원본 캔버스/fallback 및 퇴출 후 재로드 테스트를 확인한다.

### 3. 화면·상태·통신 책임
- [x] 표시 프로토콜·값을 `PetView`에서 분리하고 아이템/계정 등 독립 화면을 실제 View로 추출한다. 단순 extension 이동으로 끝내지 않는다.
- [x] store의 공통 저장/상태 반영 중복과 client의 요청/응답 중복을 제거한다. DTO·인증 저장 구현은 각각의 파일로 분리한다.
- [x] `GameSyncClientTests`와 `PetPresentation` 회귀 검증 및 앱 빌드를 실행한다.

### 4. 로그·도메인·서버 검토
- [x] 큰 미완성 JSONL 행의 보유량을 합성 입력으로 확인한다. 유효 토큰 행을 버리지 않는 개선만 구현한다.
- [x] `TrainerGame`, `HgssCombatRules`, `GameCommandService`의 책임·중복을 검토하고 안전한 공통화만 수행한다. 무리한 변경은 근거와 함께 기록한다.
- [x] 변경한 서버 코드가 있으면 해당 테스트와 `make api-lint`를 실행한다.

### 5. 통합 검증·지식 문서
- [x] `make macos-test`, 앱 빌드, `make layout-check`, diff/공백·문서 링크를 확인한다.
- [x] 줄 수 전후, 메모리 fixture의 증거와 실제 장시간 RSS 미측정 한계를 기록한다.
- [x] 현재 구조 문서와 스펙의 검증 상태를 증거에 맞춰 갱신한다.

## 실행 기록

- 2026-11-06: 사용자 설계 승인. 단일 주 에이전트가 현재 작업 트리에서 기존 변경을 보존하며 실행한다.
- 변경 전 `make macos-test`의 각 scheme이 성공했다. `make layout-check`, `git diff --check` 통과.
- 시작 시 소스 물리 줄 수: production 20,832, tests 11,080 (미커밋·미추적 소스 포함).

- 로그/픽셀 회귀: 스캔 중 요청 10,000회·취소 후 재시작, 8 MiB 행 append, 이미지 색/알파·독립 bitmap, JSON 타입·unknown field 보존을 검증했다.
- 원본 RGB 프로필을 유지하지 않으면 반투명 픽셀 색이 바뀌는 새 회귀 fixture가 실패했다. 원본 프로필 유지 후 전체 테스트를 다시 통과했다.
- 서버 검토 결과: `HgssCombatRules`는 순수 도메인 엔진이며 `GameCommandService`는 기존 명령/receipt/잠금 트랜잭션을 조정한다. PvP 회복은 별도 fighter에 적용되어 일반 회복과 무리하게 통합하지 않았다. 서버 코드·계약은 변경하지 않아 API 테스트/lint는 재실행하지 않는다.
- Ruling: 큰 미완성 행은 기존 incremental 읽기·토큰 의미를 유지하도록 보관한다. 임의 상한으로 유효 로그를 버리지 않는다. 이 메모리 한계는 runtime 문서에 명시했다.
- Ruling: 새 범용 상태 manager를 만들지 않고 store는 유스케이스 조정자로 유지한다. 파일을 작게 만들기 위한 extension 분할을 추가하지 않는다.
- 독립 read-only 리뷰: Critical/Important 없음. 추가 JSON 인코딩 변경도 별도 검토했다. 픽셀 fixture 및 취소/재시작 검증을 보강했고 누락 리소스 negative cache는 후속 minor로 기록했다.
- 최종 `make macos-test`: 178개 통과. 앱 scheme 빌드, layout/diff 및 변경 문서 상대 링크 검사 통과. 코드량·잔여 메모리 한계는 스펙에 기록했다.
