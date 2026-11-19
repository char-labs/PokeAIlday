# macOS 구조 리팩토링 기준선

Spec: [macOS 앱 구조 단계적 리팩토링](../specs/2026-11-19-macos-architecture-refactor.md) · Plan: [0·1단계](../plans/2026-11-19-macos-architecture-refactor.md)

기준 커밋: `414932d` (세이브 골든 테스트 추가 직후, 리팩토링 전). Mac: Mac15,6, macOS 27.2.

## 크기

| 범위            | 줄 수 (테스트·Derived 제외) |
| --------------- | --------------------------- |
| macOS 소스 전체 | 35,004                      |
| PetDomain       | 7,254                       |
| PetPresentation | 22,924                      |
| App             | 3,059                       |
| Platform        | 1,767                       |

800줄 넘는 파일: `PetView.swift` 2,401, `TrainerGame.swift` 1,521, `TokenUsageStore.swift` 1,350, `HGSSBattleScene.swift` 1,074, `LocalCombat.swift` 1,068, `HGSSMoveTaskVisuals.swift` 885. 1단계 대상은 앞의 세 개다.

`public` 선언 수: `TrainerGame.swift` 96, `PetView.swift` 3, `TokenUsageStore.swift` 2. 분리 뒤 이 세 타입이 차지하는 파일들의 합이 같아야 한다.

측정 명령:

```bash
find apps/macos/Projects -name '*.swift' -not -path '*/Tests/*' -not -path '*/Derived/*' | xargs cat | wc -l
```

## 1단계 끝 크기 (커밋 `c268924`)

같은 기준으로 커밋 트리를 셌다(`git show <커밋>:<파일>`, 테스트·Derived 제외). 위 표의 35,004는 작업 트리 기준이라 다른 세션의 미커밋 변경이 섞였다. 커밋 기준 비교는 아래가 정확하다.

| 항목                            | `414932d`  | `c268924`                            | 관문                      |
| ------------------------------- | ---------- | ------------------------------------ | ------------------------- |
| macOS 소스 전체 줄 수           | 34,970     | 35,125 (+155, +0.44%)                | **미달** (늘지 않아야 함) |
| `PetView.swift`                 | 2,401      | 367                                  | 통과                      |
| `TrainerGame.swift`             | 1,521      | 414                                  | 통과                      |
| `TokenUsageStore.swift`         | 1,350      | 277                                  | 통과                      |
| 새 확장 파일 중 최대            | —          | 453 (`PetView+BattlePlayback.swift`) | 통과 (≤ 800)              |
| `public` 선언 (세 타입 파일 합) | 96 / 3 / 2 | 96 / 3 / 2                           | 통과                      |

늘어난 155줄은 새 확장 파일 21개의 머리(`import`, `extension … {`, `}`)다. 옮긴 코드의 줄은 하나도 빠지거나 중복되지 않았다(파일별 비어 있지 않은 줄 다중집합 비교). 중복 제거로 줄어든 것은 `EncounterGauge` 한 곳뿐이다.

접근 수준: 다른 파일의 확장이 쓰도록 `TrainerGame`의 저장 프로퍼티 setter 32개가 `public private(set)`에서 `public internal(set)`으로, Store·PetView의 `private` 멤버 대부분이 모듈 내부로 넓어졌다. 모듈 밖 공개 API는 같다.

## 실행 중 CPU·메모리

측정 방법: `scripts/measure-macos-idle.sh <분> <out.csv>` (10초 간격 `ps`·`footprint`).

측정 대상: 실제 사용자 세이브를 건드리지 않도록 번들 ID를 바꾼 Release 빌드(`PRODUCT_BUNDLE_IDENTIFIER=com.pokeailday.macos.perf`, 분석 토큰 비움, `login-item-registration-attempted`를 미리 `true`). 기준선 빌드는 `414932d`, 비교 빌드는 1단계 끝 커밋. 두 빌드를 같은 날 같은 조건으로 1단계 관문(Task 7)에서 함께 잰다.

조건별 결과는 Task 7에서 채운다.

| 조건                                      | 기준선 `414932d` | 1단계 끝 |
| ----------------------------------------- | ---------------- | -------- |
| 펫만, 에이전트 작업 없음, 30분            |                  |          |
| 펫만, 에이전트 작업 중(춤), 30분          |                  |          |
| 로컬 야생 배틀 한 판: `PetView` body 횟수 |                  |          |
| 로컬 야생 배틀 한 판: Animation Hitches   |                  |          |

### 참고: 설치된 v0.1.18 시험 측정

스크립트 확인용으로 설치된 v0.1.18(build 20)을 1분 쟀다. 이 세션의 에이전트 작업이 진행 중이라 펫이 춤추는(30fps `TimelineView`) 상태였을 가능성이 높다.

`samples=6 cpu_avg=16.28 cpu_max=23.40 rss_avg_mb=71.0 footprint_avg_mb=73.8` (`phys_footprint_peak` 256 MB)

에이전트가 일할 때 펫이 CPU를 10~20% 쓴다는 신호다. 원인 확인과 개선은 1단계 측정 결과를 보고 정한다.
