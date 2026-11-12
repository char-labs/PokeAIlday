> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/architecture/macos-runtime.md](../../architecture/macos-runtime.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 책임 분리·코드 축소·장시간 메모리 안정화

> Status: Verified — 사용자 2026-11-06 승인, 자동 회귀 검증 완료
> Owner: repository maintainer
> Last verified against code: 2026-11-06
> Related plan: `../plans/2026-11-06-responsibility-and-memory-refactor.md`

## 의도와 범위

전체 저장소를 검토하되, 실제 책임 혼합·중복·자원 수명 문제가 확인된 경로를
작은 단위로 리팩토링한다. 기존 게임 규칙, 화면, 키보드/접근성 동작,
로그 토큰 계산·중복 제거·활동 기준점, 저장 복원·충돌 및 API 계약을 유지한다.
소스 파일을 나누기만 한 것을 전체 코드 감소로 보고하지 않는다.

## 조사 시점의 변경 전 상태

- 작업 트리에 온보딩 관련 미커밋 수정이 있다. 그 내용을 기준으로 보존한다.
- 조사 시점 `PetView.swift`는 1,662줄, `TokenUsageStore.swift`는 748줄,
  `GameSyncClient.swift`는 737줄이다. 진행 중 변경으로 수치는 변할 수 있다.
- `PetView`가 표시 계약, 메뉴·계정·아이템 화면, 전투 재생, 진화 Task와
  키보드 모니터를 함께 관리한다.
- `TokenUsageStore.refresh()`는 매번 추적하지 않는 detached Task를 만든다.
  reader의 NSLock은 동시 스캔을 직렬화하지만 대기 Task 생성은 막지 않는다.
  스캔이 갱신 간격보다 느릴 때 대기 작업이 늘 수 있다. 실제 급증 원인은 미확정이다.
- 일반 포켓몬 이미지 캐시는 퇴출 정책이 없다. 전투 이미지는 이미 16개 LRU를 사용한다.
  따라서 모든 이미지 캐시가 무제한이라는 전제로 변경하지 않는다.
- 전투·관장 이미지 저장소에 APNG 프레임 디코딩·시간 선택 코드가 중복된다.
- JSONL 리더는 64 KiB 청크를 사용하지만 미완성 한 줄은 제한 없이 보관한다.
- 서버의 대형 파일 후보는 `HgssCombatRules`와 `GameCommandService`다.
  크기만으로 분리하지 않고 기존 순수 도메인/트랜잭션/모듈 경계를 먼저 검토한다.

## 접근 방식

제안: 기존 모듈 안에서 실제 책임을 분리하고 중복 구현을 통합한다. 신규 프레임워크,
범용 매니저 계층, 별도 루트 실행기는 추가하지 않는다. 우선 macOS의 화면·상태·통신과
메모리 경로를 다루고 서버도 검토하여 검증 가능한 중복만 같은 기준으로 개선한다.
파일 길이 제한을 맞추기 위한 extension 분할이나 저장/동기화 구조의 전면 교체는
책임 개선 효과 또는 위험 대비 이득이 부족하므로 선택하지 않는다.

## 수락 기준

- 기존 미커밋 변경을 보존하며 변경 전 스냅샷과 이번 변경량을 분리한다.
- View는 표시·사용자 입력, 상태 객체는 유스케이스 조정, 통신/파싱은 해당 어댑터가 맡는다.
  검증·오류 처리·멱등성·명령 순서는 이동 전후 유지한다.
- 원본 로그를 업로드·계측 수집하거나 저장하지 않는다. 새 외부 의존성은 도입하지 않는다.
- 갱신은 동시에 하나의 로그 스캔만 보유하도록 하고 종료/업데이트 시 작업 수명을 관리한다.
  오래 걸리는 스캔에서 요청 누적과 취소 후 상태 반영을 회귀 테스트한다.
- 이미지 디코딩을 공유하고 캐시 보유량을 제한한다. 프레임·시간·캔버스·fallback을 보존한다.
  반복 접근·다수 종 로드·캐시 퇴출 후 재로드를 검사한다.
- 로그의 잘린 행, append, 교체/축소, 누적 값·중복 ID, 초기 기준점을 기존 테스트로 보존한다.
  유효한 큰 행을 임의로 무시하는 크기 제한은 승인 없이 추가하지 않는다.
  무제한 행 보관은 별도 회귀 fixture로 조사하고, 의미를 보존할 해법만 구현한다.
- 책임 분리와 중복 제거 결과를 파일별 전후 및 전체 production/test 줄 수로 구분한다.
  테스트·문서 추가를 숨기거나 임의의 감소 목표로 검증·기능을 삭제하지 않는다.
- 실제 RSS 측정 없이 메모리 감소 MB/비율이나 과거 장애 원인 확정을 주장하지 않는다.
  합성 fixture/반복 테스트와 실제 장시간 앱 프로파일링의 증거를 구분한다.

## 검증과 문서

관련 현재 스펙: [로그 수집](../../specs/2026-10-31-local-token-usage-design.md),
[HGSS 화면](../../specs/2026-11-05-hgss-battle-reproduction.md),
[저장·동기화 구조](../../architecture/server-and-sync.md).
완료된 기존 계획은 현재 구현을 설명하는 근거로 사용하지 않는다.

변경 경로에 따라 `make macos-test`, 앱 빌드, `make api-lint`와 서버 대상 테스트,
`make layout-check`, 변경 diff/공백 및 문서 링크를 검증한다.
현재 지식 문서에는 실제 변경한 책임·자원 수명과 측정 한계만 갱신한다.
커밋·푸시·배포는 포함하지 않는다.

## 승인

사용자가 2026-11-06 이 설계를 승인했다. 구현 완료·검증은 별도로 기록한다.
표시 동작·도메인 규칙·데이터 형식·스캔 의미를 바꾸는 필요가 확인되면 먼저 결정을 받는다.

## 구현·검증 결과

- `TokenUsageScan`이 blocking read 하나의 수명을 소유한다. 취소 후 결과 전달을 막고,
  실제 read 완료 전에는 다음 read를 시작하지 않는다. 업데이트 준비/객체 해제 시 작업을 취소한다.
- APNG 디코딩·시간 선택을 `SpriteAnimation`으로 통합했다. 펫 이미지·메뉴 아이콘도
  `NSCache` 퇴출 정책을 사용한다. 독립 bitmap과 원본 RGB 프로필로 프레임의 픽셀/알파를 보존한다.
- 계정/회복 UI와 표시 계약을 분리했다. 도메인 값과 코덱을 aggregate 파일에서 분리하고
  같은 로컬 회복 효과와 HTTP 응답 처리의 중복을 줄였다. JSON 값은 중간 `Any` 트리 없이 인코딩한다.
- 서버 엔진/명령 서비스도 검토했다. 순수 규칙, fighter와 snapshot의 차이, 기존 명령/receipt
  트랜잭션을 보존하기 위해 서버 코드는 변경하지 않았다. API 테스트와 lint는 재실행하지 않았다.
- `make macos-test`: 178개 통과. GameSyncClientTests 7, DesktopPetWindow 2,
  PetDomain 63, TokenUsageTracking 15, PetPresentation 78, AppUpdates 8, GameNotifications 5.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -workspace apps/macos/PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build`: 성공.
- `make layout-check`, `git diff --check`, 변경한 문서 6개의 상대 링크 검사: 통과.
- 새 scan/decoder/JSON API의 실패 테스트를 확인한 뒤 구현했다. 비대칭 색/알파 fixture에서
  RGB 프로필 변환 차이를 발견하고 원본 프로필 유지로 수정한 뒤 전체 테스트를 다시 통과했다.
- 독립 read-only 코드 리뷰와 최종 JSON 변경 리뷰에서 Critical/Important 발견 사항이 없었다.
  취소 후 재시작과 픽셀 비교를 보강했다. 누락 리소스 negative cache는 후속 minor다.

### 코드량

시작 당시 작업 트리(온보딩 미커밋/미추적 소스 포함)와 비교한 물리 줄 수다.
소스 확장자 Swift/Kotlin/Kotlin script/TS/TSX/JS/MJS/Python/Shell/SQL/CSS를 포함하며
문서·데이터·빌드 산출물은 제외한다. 파일 이동은 실제 삭제로 세지 않는다.

| 범위 | 변경 전 | 변경 후 | 변화 |
| --- | ---: | ---: | ---: |
| 전체 운영 소스 | 20,832 | 20,827 | -5 |
| 전체 테스트 소스 | 11,080 | 11,287 | +207 |
| `PetView.swift` | 1,662 | 1,328 | -334 |
| `GameSyncClient.swift` | 737 | 604 | -133 |
| `TrainerGame.swift` | 632 | 448 | -184 |
| `TokenUsageStore.swift` | 748 | 750 | +2 |

대형 파일의 감소는 대부분 책임 분리로 옮긴 코드이며 전체 코드 감소가 아니다.
중복·미사용 구현 제거분은 수명 관리·캐시·경계 코드 추가로 거의 상쇄됐다.

### 한계

장시간 앱 사용의 RSS/peak memory, 실제 메모리 압력과 과거 급증의 원인은 미측정이다.
큰 미완성 행과 중복 제거 메타데이터는 기존 의미를 보존하므로 여전히 입력 크기에 비례한다.
`NSCache`의 count/cost 설정은 OS 정책 힌트이며 정확한 메모리 상한 보장은 아니다.
상세 수명/검증 경계는 [macOS 실행 구조](../../architecture/macos-runtime.md)에 기록했다.
앱 실행·배포는 수행하지 않았다. 검증 후 사용자 요청에 따라 커밋·푸시한다.
