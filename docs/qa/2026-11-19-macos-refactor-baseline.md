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
