# 크래시 진단 분석 (MetricKit → Mixpanel)

- 상태: Implementing (실제 크래시 수신 확인 남음)
- 요청: 2026-12-04 사용자 — 라운지 설정 크래시 제보 뒤 "MetricKit → Mixpanel로 해줘". Crashlytics·Sentry 대신 새 SDK·업체 없이 기존 Mixpanel로 보내기로 정했다.
- 관련: [macOS 개인정보 안내](../operations/macos-privacy.md), [에이전트 하네스](../operations/agent-development-harness.md)(크래시 점검 규칙 `crash-safety`·에이전트 `crash-audit`)

## 변경

macOS가 MetricKit으로 넘겨주는 크래시 진단(`MXCrashDiagnostic`)을 받으면 진단 하나당 `app_crashed` 이벤트 하나를 기록한다. 보통 크래시 다음 실행에 도착한다.

| 속성                                       | 값                                                                                                     |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------------ |
| `crashVersion`, `crashBuild`               | 크래시 난 앱 버전과 빌드 번호(진단 메타데이터)                                                         |
| `exceptionType`, `exceptionCode`, `signal` | Mach 예외 종류·코드와 시그널 번호(없으면 빠짐)                                                         |
| `appFrames`                                | 크래시 난 스레드에서 위쪽부터 앱 실행 파일 프레임 최대 8개의 텍스트 세그먼트 오프셋(16진수, 쉼표 구분) |
| `appBinaryUUID`                            | 그 실행 파일의 UUID. 같은 빌드의 dSYM을 고르는 데 쓴다                                                 |

- 함수 이름은 앱에서 풀지 않는다. 배포 담당자가 릴리스 dSYM으로 `atos`를 돌려 오프셋을 줄로 바꾼다(`build-dmg.sh`가 dSYM을 DMG 옆에 남긴다).
- 보내지 않는 것: 다른 라이브러리 프레임, 종료 사유 문구, 메모리 영역 정보, 파일 경로, 세이브·로그 내용. 이벤트 속성은 기존처럼 스칼라 값만 쓴다.
- 분석이 꺼진 빌드(토큰 없음)는 다른 이벤트처럼 아무것도 보내지 않는다.

## 제약

- MetricKit은 OS가 진단을 넘겨줄 때만 동작한다. 서명·공증 안 된 DMG 빌드에서도 오는지는 실제 크래시로 확인해야 한다.
- 크래시 리포트(`.ips`)를 직접 읽거나 올리지 않는다.

## 검증

- `CrashDiagnosticAnalyticsTests`: 진단 JSON 고정 예시에서 앱 프레임만 위에서부터 최대 8개 고르고, 메타데이터를 속성으로 옮기며, 앱 프레임이 없어도 이벤트를 만든다.
- 남은 것: 릴리스 빌드에서 일부러 크래시를 낸 뒤 다음 실행에 Mixpanel이 `app_crashed`를 받고, dSYM으로 오프셋이 크래시 줄로 풀리는지 확인.
