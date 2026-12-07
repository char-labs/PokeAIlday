# ADR-0003: Windows 앱은 Rust로 만들고 macOS 앱은 Swift를 유지한다

**상태:** 승인됨 — 2026-12-06 사용자가 [Windows 앱 1차 명세](../specs/2026-12-06-windows-app.md)의 제안을 확정했다.

**일자:** 2026-12-06

## 결정

1. Windows 앱(`apps/windows`)은 Rust와 Win32 API(`windows-sys`)로 만든다. GUI 프레임워크와 async 런타임은 쓰지 않는다. 기준은 메모리·CPU·배터리 효율이 첫째, 개발의 단순함이 둘째다. 후보 비교는 명세에 있다.
2. macOS 앱은 Swift로 유지한다. 전체나 일부를 Rust로 옮기지 않는다.
3. Windows 코어(`apps/windows/src/lib.rs`: 성장·토큰 읽기·세이브)는 OS와 무관한 라이브러리로 둔다. 그래서 나중에 공유 여부를 다시 판단할 수 있다.

## macOS 앱의 Rust 전환 검토 (2026-12-06)

사용자가 macOS 앱도 Rust로 전환할 수 있는지, 사이드이펙트와 병목이 없는지 확인을 요청했다. 근거는 2026-12-06의 `main`(e8fd7e89) 소스다.

### 규모와 의존성

- Swift 소스는 약 51,000줄이다. 화면(Presentation)이 34,000줄, 게임 규칙(Domain)이 11,600줄, 앱 조립이 3,900줄, 플랫폼 모듈이 3,700줄이다. 테스트는 약 38,000줄이다.
- 화면 코드는 AppKit(169개 파일)·SwiftUI(157개)·CoreGraphics·CoreText·ImageIO·SceneKit에 묶여 있다. 앱은 Sparkle(업데이트)·Mixpanel(분석)·MetricKit(크래시 진단)·UserNotifications·Network/dnssd(근처 대전)·CryptoKit(세이브 봉인)을 쓴다.
- Domain은 `Foundation`만 쓴다. 기술적으로 옮길 수 있는 부분은 Domain과 토큰 읽기(`TokenUsageTracking`)뿐이다.

### 전체 전환: 하지 않는다

Rust에는 SwiftUI·AppKit 수준의 macOS 네이티브 UI가 없다. HGSS 화면 34,000줄은 사실상 처음부터 다시 만들어야 한다. Sparkle·MetricKit·알림·로그인 항목은 여전히 Swift나 Objective-C가 필요하므로 Swift 셸도 남는다. 재개발 비용에 비해 얻는 것이 없다.

### 부분 전환(규칙만 Rust, 화면은 Swift): 하지 않는다

가능은 하다. Rust 정적 라이브러리를 C ABI나 UniFFI로 Swift에 붙이는 방식이다. 하지만 아래 사이드이펙트가 있다.

1. **세이브 호환(가장 큰 위험)**: 현재 세이브는 Swift `Codable` JSON이고 `SaveCompatibilityTests`의 골든 fixture가 형식을 고정한다. `LocalSaveCipher`는 CryptoKit으로 봉인하며 키 운영은 저장소 밖에 있다. Rust 쪽 직렬화와 봉인이 한 바이트라도 다르면 기존 사용자의 세이브를 읽지 못한다.
2. **근처 대전 불일치**: 근처 대전은 두 앱이 같은 계산을 하고 결과를 대조한다([ADR-0002](0002-local-game-and-online-services.md)). 전환 버전과 이전 버전이 섞이면 난수·반올림 차이로 대전이 어긋날 수 있다. 교환의 합법성 검사(`PokemonLegality`)도 같은 문제를 안는다.
3. **크래시 진단**: MetricKit 보고는 앱 프레임 오프셋과 dSYM으로 줄 번호를 푼다. Rust 코드의 심볼도 릴리스 dSYM에 넣어야 하고, `panic`이 나면 크래시 형태가 달라진다.
4. **빌드와 릴리스**: Tuist·xcodebuild에 cargo 단계를 더하고, arm64와 x86_64 universal 정적 라이브러리를 만들어야 한다. `build-dmg.sh`와 릴리스 검증, CI 시간이 모두 바뀐다.
5. **테스트 이식**: Domain 테스트 13,000줄을 Rust로 옮기거나 경계 너머에서 다시 검증해야 한다.

병목도 있다.

- **FFI 경계 복사**: SwiftUI 뷰는 `@Observable` 상태를 자주 읽는다. 상태가 Rust에 있으면 읽을 때마다 경계를 넘으며 복사나 직렬화가 생긴다. 스냅샷 단위로 설계하지 않으면 지금보다 CPU를 더 쓴다.
- **문자열 변환**: 종 이름·기술 이름처럼 화면에 자주 쓰는 문자열이 UTF-8과 Swift `String` 사이를 오간다.

얻는 효율도 작다. macOS 앱의 메모리와 CPU는 주로 SwiftUI 렌더링, 이미지 캐시(APNG 디코딩), 작업 감지의 350ms 주기 폴링(`TokenUsageStore.swift`의 `Task.sleep(for: .milliseconds(350))`)에서 나온다. 게임 규칙 계산이 원인이 아니므로 규칙을 Rust로 옮겨도 이 비용은 줄지 않는다.

### 대신 할 수 있는 것

- macOS의 효율을 높이려면 Swift 안에서 FSEvents 기반 감시로 폴링을 줄이는 편이 훨씬 싸고 효과적이다. 필요하면 별도 명세로 다룬다.
- Swift와 Rust가 같은 규칙을 따로 구현하므로 규칙이 서로 어긋날 수 있다. 성장 공식과 토큰 파서는 macOS 테스트와 같은 입력·기대값으로 Rust 테스트를 둔다(`growth.rs`, `usage.rs`). 규칙을 바꿀 때는 두 쪽 테스트를 함께 바꾼다.

## 결과

- Windows는 런타임 없이 exe 하나로 배포하고, 대기 메모리 20 MB 이하를 목표로 한다.
- macOS 빌드·세이브·릴리스 절차는 바뀌지 않는다.
- 두 앱이 같은 규칙을 다시 구현하는 비용이 생긴다. Windows 범위를 늘릴 때마다(조우·배틀 등) 이 비용과 공유 코어 전환을 다시 비교한다.
