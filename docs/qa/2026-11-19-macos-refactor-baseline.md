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

측정 대상: 실제 사용자 세이브·키체인을 건드리지 않도록 번들 ID를 바꾼 빌드(`PRODUCT_BUNDLE_IDENTIFIER=com.pokeailday.macos.perf`, 분석 토큰 비움). Release 빌드는 소유자 전용 빌드 도구가 필요해 Debug 구성에 `SWIFT_OPTIMIZATION_LEVEL=-O`를 줬다. 측정용 작업 트리에서만 인스턴스 잠금 경로와 키체인 서비스 이름을 번들 ID로 바꿨다(커밋하지 않음). 기준선 빌드는 `414932d`, 비교 빌드는 2단계 직전 `74b1800`(1단계 끝 이후 변경 포함).

2026-11-19 14:07~15:10에 두 빌드를 번갈아 10분씩 3회 쟀다(빌드별 표본 180개). 스타터 하나를 고른 뒤 메뉴를 닫고 펫만 띄운 상태다. 같은 시간에 이 세션이 빌드·테스트를 돌리고 에이전트 작업을 했으므로 펫은 춤추는 상태가 섞였고, 배경 부하도 일정하지 않다.

| 회차 | CPU 평균 기준선 → 비교 | phys footprint 평균 기준선 → 비교 |
| ---- | ---------------------- | --------------------------------- |
| 1    | 10.57% → 10.04%        | 33.3 MB → 29.6 MB                 |
| 2    | 9.89% → 10.64%         | 30.0 MB → 29.3 MB                 |
| 3    | 8.31% → 11.64%         | 29.8 MB → 30.2 MB                 |
| 전체 | 9.59% → 10.77%         | 31.0 MB → 29.7 MB (최대 35 → 32)  |

판정: 메모리는 같거나 조금 낫다. CPU는 회차마다 방향이 바뀌고 차이(1.2%p)가 회차 간 흔들림(8.3~11.6%)보다 작아 이 측정으로는 나빠졌다고도 좋아졌다고도 말할 수 없다. 조용한 환경에서 다시 재야 확정된다.

재지 않은 것: 에이전트 작업 유무를 나눈 30분 조건, 배틀 한 판의 `PetView` body 횟수, Animation Hitches(Instruments가 필요해 남겼다).

### 참고: 설치된 v0.1.18 시험 측정

스크립트 확인용으로 설치된 v0.1.18(build 20)을 1분 쟀다. 이 세션의 에이전트 작업이 진행 중이라 펫이 춤추는(30fps `TimelineView`) 상태였을 가능성이 높다.

`samples=6 cpu_avg=16.28 cpu_max=23.40 rss_avg_mb=71.0 footprint_avg_mb=73.8` (`phys_footprint_peak` 256 MB)

에이전트가 일할 때 펫이 CPU를 10~20% 쓴다는 신호다. 원인 확인과 개선은 1단계 측정 결과를 보고 정한다.
