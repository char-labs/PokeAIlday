# Change spec: Windows 앱 1차 — 데스크톱 펫과 토큰 성장

Status: Implementing
Owner: char-yb
Approval: 2026-12-06 사용자 요청. "이제 이 작업트리안에서 해야할 것은 윈도우 OS 환경에서 개발이야. 윈도우 개발에 있어서 가장 메모리를 적게 들고 개발을 간단하게 하는 언어 선정하여 apps 경로에 window 경로 추가하고, 개발을 진행하기 위해서 스펙을 작성해줘". 같은 날 효율 우선 요구를 더했다(아래 "효율 원칙"). 같은 날 "제안대로 확정하고 구현 시작해줘"로 D1~D5를 제안대로 확정했다.
Current contract: [모노레포 구조](../architecture/monorepo.md), [성장·작업 반응](../domain/progression.md), [macOS 실행 구조 — 로그 스캔](../architecture/macos-runtime.md#로그-스캔)
Related plan: [Windows 앱 1차 구현 체크리스트](../plans/2026-12-06-windows-app.md), [ADR-0003](../adr/0003-windows-app-language.md)

## 언어 선정: Rust + Win32 API (`windows-sys`)

기준은 사용자가 정한 우선순위를 따른다. 가장 중요한 것은 Windows에서의 메모리·CPU·배터리 효율이고, 그다음이 개발의 단순함이다(2026-12-06 추가 요청: "개발 시 윈도우 환경에서 메모리와 CPU, 배터리 효율이 좋게 개발을 진행해야해. 그 점이 제일 중요해").

| 후보                       | 실행 메모리(투명 펫 창 하나, 추정)        | 배포물                                  | 개발 난이도                                      | 판단            |
| -------------------------- | ----------------------------------------- | --------------------------------------- | ------------------------------------------------ | --------------- |
| **Rust + `windows-sys`**   | 수 MB~20 MB (런타임·GC 없음)              | exe 하나                                | 문법 학습 비용은 있으나 cargo 하나로 빌드·테스트 | **선정**        |
| C++ + Win32                | Rust와 비슷함                             | exe 하나 + VC++ 런타임                  | 빌드 도구(CMake·MSVC)·메모리 안전성 부담이 큼    | 탈락            |
| C# + WinForms/WPF (.NET 8) | 40~80 MB (CLR·GC)                         | .NET 런타임 또는 큰 self-contained 묶음 | 가장 쉬움. 단 WinForms/WPF는 NativeAOT 미지원    | 메모리에서 탈락 |
| Go + Win32 syscall         | 10~25 MB (GC)                             | exe 하나                                | 쉬움. 레이어드 창·GUI 바인딩 생태계가 얇음       | 차선            |
| Tauri / Electron           | WebView2·Chromium 프로세스 때문에 100 MB+ | 설치형                                  | 웹 지식으로 쉬움                                 | 메모리에서 탈락 |

선정 이유:

- 데스크톱 펫은 항상 떠 있는 프로그램이다. 그래서 상주 메모리와 대기 중 CPU 깨움 횟수가 가장 중요하고, GC나 웹 런타임이 없는 Rust와 C++이 유리하다. GC는 주기적으로 깨어나 힙을 훑고, WebView는 별도 렌더 프로세스를 띄운다.
- 둘 중 Rust는 표준 빌드 도구(cargo)와 테스트 러너가 내장되어 있고, 메모리 안전성을 컴파일러가 보장한다. 따라서 C++보다 개발 절차가 단순하다.
- 개발자가 Mac에서 작업한다. 토큰 계산·세이브·XP 같은 순수 로직은 Mac에서 `cargo test`로 바로 검증하고, Win32 코드는 `cargo check --target x86_64-pc-windows-msvc`로 컴파일 오류까지 확인할 수 있다. 실제 실행은 Windows 기기나 VM에서 한다(CI는 2026-12 main에서 없앴다).
- GUI 프레임워크(egui·Slint 등)를 쓰지 않는다. 투명 배경의 펫 창은 Win32 레이어드 창(`UpdateLayeredWindow`)이 표준 방식이고, 프레임워크를 얹으면 메모리와 의존성만 는다. 메뉴는 1차에서 트레이 아이콘의 네이티브 팝업 메뉴로 충분하다.

의존성은 `windows-sys`(Win32), `serde`·`serde_json`(JSONL 파싱·세이브), `png`(스프라이트 디코딩)로 시작한다. 새 의존성은 이 셋으로 안 되는 이유가 있을 때만 추가한다. 세션 활동 규칙(2026-12-13)은 새 crate 없이 `windows-sys` 기능 `Win32_System_Diagnostics_ToolHelp`·`Win32_NetworkManagement_IpHelper`·`Win32_Networking_WinSock`만 더했다(프로세스 목록, TCP 대기 소켓). 명령 문구 판정은 regex crate 대신 손으로 옮겼다. 스타팅 가방 판(private-assets `744451e`)이 무손실 WebP라 `image-webp`(순수 Rust, 하위 의존성 `byteorder-lite`·`quick-error`)를 더했다(2026-12-20). PNG로 바꿔 배포하면 8장이 6.7 MB에서 9.2 MB로 늘어난다.

## 효율 원칙 (최우선 요구)

모든 구현 결정에서 메모리·CPU·배터리 효율을 기능보다 먼저 지킨다. 아래 원칙을 어기는 구현은 기능이 맞아도 완료로 보지 않는다.

1. **바쁜 루프 금지**: 고정 주기로 화면을 다시 그리거나 폴더를 훑는 루프를 두지 않는다. 메인 스레드는 `GetMessageW`로 잠들어 있다가 이벤트가 올 때만 깬다.
2. **바뀔 때만 그리기**: 스프라이트 프레임이 바뀔 때만 `UpdateLayeredWindow`를 호출한다. 대기 모션은 원본 프레임 지연을 따르되 초당 8회를 넘지 않고, 춤도 원본 지연 이상으로 빨리 그리지 않는다.
3. **보이지 않으면 멈춤**: 펫을 숨겼거나, 화면이 꺼졌거나, 세션이 잠겼으면(`WM_POWERBROADCAST`·`GUID_CONSOLE_DISPLAY_STATE`, `WTSRegisterSessionNotification`) 애니메이션 타이머를 끈다. 토큰 적립은 계속한다.
4. **합칠 수 있는 타이머**: 애니메이션 타이머는 `SetCoalescableTimer`에 허용 오차를 줘서 OS가 다른 깨움과 묶을 수 있게 한다. 작업이 쉬는 시점(턴의 60초 무응답, 도구 11분 상한, 서버 판정 3분)은 기록 읽기 스레드가 다음 시각까지만 기다려 판단하고, 백그라운드 명령의 끝은 그 프로세스 핸들을 기다려 안다(2026-12-13).
5. **파일 감시는 이벤트로**: 기록 폴더는 `ReadDirectoryChangesW`로 변경 알림을 받고, 바뀐 파일만 마지막 offset부터 읽는다. macOS의 350ms·3초 주기 탐색을 옮기지 않는다. 알림이 안 되는 폴더(네트워크 드라이브 등)만 30초 주기로 확인한다.
6. **배터리 모드**: 배터리 절약 모드(`GUID_POWER_SAVING_STATUS`)나 배터리 전원일 때 애니메이션을 초당 4회 이하로 낮춘다(춤은 0.36초마다 한 번, 초당 약 2.8회). 파일 읽기 작업 스레드는 EcoQoS(`SetThreadInformation`의 `ThreadPowerThrottling`)로 효율 코어·저전력 스케줄을 요청한다.
7. **스레드 셋**: UI 스레드, 기록 읽기 스레드, 세이브 쓰기 스레드만 둔다. UI 스레드에서는 파일 입출력·DPAPI·대기를 하지 않는다(2026-12-06 "응답 없음" 방지 요구, [Windows 앱 지침](../../apps/windows/AGENTS.md)). async 런타임(tokio 등)을 넣지 않는다.
8. **메모리 상한**: 현재 대표 펫의 프레임만 미리 곱한 BGRA로 디코딩해 보관하고, 다른 종의 그림은 들고 있지 않는다. JSONL은 64 KiB 청크로 읽고 행 단위로 파싱한 뒤 버린다. 중복 제거용 ID는 파일별로 두고, 오래된(11분 넘게 바뀌지 않은) 파일의 상태는 offset만 남긴다.
9. **측정으로 확인**: 효율 목표는 아래 수용 기준의 수치로 검증하고, 회귀를 막기 위해 측정 방법(작업 관리자·`Get-Process`·Windows Performance Recorder의 CPU/깨움 추적)과 결과를 QA 기록에 남긴다.

## Change and acceptance

macOS 앱 전체(배틀·라운지·교환 등)를 옮기지 않는다. 1차는 "작업하면 펫이 반응하고 토큰으로 자란다"는 핵심 경험만 Windows에 만든다.

1. `apps/windows`에 cargo 프로젝트가 있고, Windows 10/11에서 실행 파일 하나로 실행된다. 지원 범위와 버전별 차이는 아래 "Windows 버전별 동작"에 둔다.
2. 실행하면 작업 표시줄 위 바탕화면에 배경이 투명한 펫 창이 항상 위에 뜬다. 창은 드래그로 옮길 수 있고, 위치는 다음 실행에 유지된다.
3. 트레이 아이콘이 있고, 메뉴에 펫 보이기/숨기기와 종료가 있다.
4. 첫 실행에서 스타터 3종 중 하나를 고른다. 스타터 확정 전 사용량은 소급하지 않는다([성장 계약](../domain/progression.md#현재-로컬-성장-계약)). 화면은 macOS와 같다(D4).
   - 펫 자리(작업 표시줄 위 오른쪽)에 작은 가방과 "첫 포켓몬 고르기"가 뜬다(macOS `StarterInvitationView`). 누르면 가방 화면 창이 열린다.
   - 가방 화면(512×384, DPI 배율 적용)은 macOS `StarterBriefcaseView`를 그대로 옮긴다: 직접 그린 가방 그림(`StarterBriefcaseArtwork`), 몬스터볼 3개와 고른 볼의 들썩임·화살표, 아래에서 위로 4단계로 드러나는 열림, "어느 포켓몬과 함께할까요?" 대화창, 고른 뒤 흰 원 안의 원본 정면 스프라이트(`HGSSPokemonEntry`)와 분류·이름, "이 포켓몬으로 하겠습니까?"와 함께하기(0.5초 뒤 활성)·다시 고르기.
   - 입력도 같다: ←/→·1~3으로 고르고 Enter로 확인, 미리보기에서 ←/→로 버튼을 옮기고 Esc로 되돌아간다. 마우스는 볼 위에 올리면 고르고 누르면 미리보기, 버튼을 누르면 실행한다.
   - 글꼴은 macOS와 같은 Galmuri11·Galmuri9(OFL)를 실행 파일 옆 `Fonts`에서 이 프로세스 전용으로 등록한다. 없으면 시스템 글꼴로 그린다. 정면 스프라이트가 없으면 몬스터볼 자리 없이 이름만 보인다.
   - 가방 화면을 닫으면 앱을 끝낸다(세이브를 만들지 않는다). 다음 실행에 다시 가방이 뜬다.
5. `%USERPROFILE%\.claude\projects`와 `%USERPROFILE%\.codex\sessions`(그리고 앱을 실행한 환경의 `CLAUDE_CONFIG_DIR`·`CODEX_HOME`이 가리키는 폴더)의 JSONL을 읽어, macOS와 같은 규칙으로 유효 토큰을 센다. Claude는 출력만, Codex는 출력에 직전 호출보다 늘어난 프롬프트(`input_tokens`, 캐시 포함)의 3분의 1을 더해 캐시 설정과 상관없이 같게 센다(macOS 3c117cdd, 2026-12-21 Windows 반영). Claude는 응답 ID별로, Codex는 같은 누적 합계가 반복된 줄을 중복으로 거른다. 한 분에 6,000 토큰을 넘는 몫은 절반만 적립한다. Antigravity·Gemini CLI·OpenCode·Cursor 기록도 읽는다([변경 기록](2026-12-28-more-agent-usage-sources.md)).
6. 펫의 춤과 토큰 적립은 macOS `AgentActivityReader`와 같은 규칙을 따른다([확인된 작업과 펫 반응](../domain/progression.md#확인된-작업과-펫-반응), 2026-12-13 사용자 요청으로 1차의 "새 줄이면 춤, 60초 뒤 대기"를 대체). 프롬프트로 시작한 턴만 춤추고 적립하며, 턴이 끝나면 바로 쉰다. 도구 실행(최대 11분), 조용해졌다 이어지는 턴, 권한 대기(`%USERPROFILE%\.claude\sessions\<pid>.json`)와 사용자 질문 대기, 실행 전에 시작된 턴(춤만, 적립 없음), 서브에이전트·인계 턴, `/loop`·예약·다른 세션 메시지로 시작한 턴(macOS `8d9e2dbf`·`7510510d`), Codex·Claude 백그라운드 명령과 `task_notification` 턴, 끄기 전까지 도는 명령(쉼)을 Claude·Codex 모두 같은 표로 판단한다(`apps/windows/src/activity.rs`, 행마다 테스트). 실행 전부터 있던 기록은 기준점으로만 쓰고, 파일이 다시 자랄 때 끝 256 KiB만 읽어 실행 전 턴·명령을 찾는다. Windows 차이: 프로세스는 Toolhelp32·`GetProcessTimes`로 부모·이름·시작 시각만 보고, 명령 프로세스의 명령줄(`NtQueryInformationProcess`, 8.1 이상)·TCP 대기(`GetExtendedTcpTable`)·CPU 시간을 macOS `ServiceProcessProbe`처럼 쓴다. Claude 명령의 출력 파일을 연 프로세스는 Restart Manager(`RmGetList`)로 확인하고(macOS `hasOpenFile`), 목록을 못 얻으면 시작 시각 일치로 판단한다. 실행 중인 `claude`·`codex`·`copilot`(npm으로 설치한 `node` 포함) 프로세스 환경에서 `CLAUDE_CONFIG_DIR`·`CODEX_HOME`·`COPILOT_HOME` 값만 읽어 홈 폴더를 찾고(`AgentHomes`, PEB 읽기), 찾은 경로는 `%APPDATA%\PokeAIlday\agent-homes.json`에 경로만 남긴다. 다시 찾는 시점은 앞 창이 바뀔 때와 감시 스레드가 깰 때이며 3초에 한 번 이하다(macOS는 3초 주기, Windows는 쉬는 동안 깨지 않는다). 기본 홈에서는 Orca의 Codex 런타임 홈(`%APPDATA%\orca\codex-runtime-home\home\sessions`), Orca 프로필마다의 상태 폴더(`%APPDATA%\orca\claude-profiles\*\home\sessions`), Claude Work(명령은 VM 안이라 기록만 믿고 최대 11분)도 본다. Work 기록은 스토어(MSIX)판 Claude Desktop이 쓰는 `%LOCALAPPDATA%\Claude-Data\anthropicpbc.claude_fnn82j28hfe8t\local-agent-mode-sessions`와 예전 버전의 `%APPDATA%\Claude\local-agent-mode-sessions`를 함께 본다(2026-12-15 VM의 Claude Desktop 19.9903.1.0에서 확인: `%APPDATA%\Claude`는 없고 데이터 폴더의 README가 이 위치를 안내한다. 그 아래 Mac Claude Code 실제 기록을 재생하면 남은 토큰이 +1148, 수정 전 빌드는 0). Orca 경로는 macOS `Application Support`에 대응하는 추정 경로이며 실제 Windows판 Orca에서 확인하지 못했다. Claude Desktop이 앞 창이고 60초 안에 입력이 있으면 춤추고, Claude Desktop·ChatGPT·Codex 앱 사용 시간은 `DesktopActivityTracker`처럼 만남 게이지를 채운다(300초에 가득, 10초씩 묶음, 토큰 적립 뒤 2분 멈춤). 앞 창은 `EVENT_SYSTEM_FOREGROUND`로 알고, 2초 표본 타이머는 지원 앱이 앞에 있을 때만 돈다. Computer Use 도우미 신호는 Windows판 구조를 확인하지 못해 옮기지 않았다. 실행할 때 살아 있는 Claude 세션(상태 파일의 pid)과 11분 안에 바뀐 Claude 기록, 24시간 안에 바뀐 Codex 기록은 끝 2 MiB만 한 번 읽어 아직 도는 명령과 열린 턴을 되살린다(적립 없음).
7. 유효 토큰은 [성장 v3](2026-11-05-token-growth-v3.md) 공식(진행도 1점 = `1000 × 레벨² / 25` 토큰, 레벨당 100점, 최대 100)으로 레벨을 올린다. 로컬 플레이는 유효 토큰 1개를 1.8로 세고, 야생 만남 게이지는 300 크레딧(3만 토큰)에 찬다(macOS 83e44664, 2026-12-21 Windows 반영). 같은 입력은 macOS와 같은 레벨·진행도를 낸다. 이 동등성을 고정 입력 테스트로 확인한다.
8. 세이브는 `%APPDATA%\PokeAIlday\local-v1\game.json`에 원자적으로 쓴다(임시 파일에 쓴 뒤 교체, 직전 정상본 백업). 손상된 세이브는 백업으로 복구한다. 디스크와 배터리를 아끼려고 진행은 최대 30초마다, 그리고 종료·로그오프 때 저장 스레드가 쓴다. 따라서 강제 종료 시 최근 30초 이내의 진행은 잃을 수 있다.
9. 한 사용자 세션에서 한 프로세스만 펫·토큰 감시를 한다(named mutex). 두 번째 실행은 기존 펫을 보이게 한 뒤 종료한다.
10. 효율 수용 기준(Windows 11, 10분 측정 평균):
    - 메모리: 개인 작업 집합이 대기 중 20 MB 이하, 춤추는 중 30 MB 이하
    - CPU: 에이전트 작업이 없을 때 평균 0.1% 미만, 춤추는 중 평균 1% 미만
    - 깨움: 펫을 숨겼거나 화면이 꺼졌을 때 파일 변경이 없으면 타이머 깨움 0회
    - 배터리: `powercfg /energy` 보고서에 이 앱이 타이머 해상도 상향·과도한 CPU 사용 항목으로 나오지 않는다
    - 시작: 실행 뒤 펫 창이 1초 안에 보인다

Windows 버전별 동작:

| 환경                             | 동작                                                                                                                                                                                                  |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Windows 7·8·8.1                  | 지원하지 않는다. Rust 표준 라이브러리가 Windows 10 이상만 지원해 실행 파일이 로드되지 않는다.                                                                                                         |
| Windows 10 1507·1511             | 실행된다. `GetDpiForWindow`(1607부터)는 실행 중에 찾아 쓰고, 없으면 화면 DPI를 쓴다. 매니페스트의 `dpiAware`(`true/pm`)로 흐리게 확대되지 않는다.                                                     |
| Windows 10 1607                  | 모니터별 DPI(`PerMonitor`)로 그린다.                                                                                                                                                                  |
| Windows 10 1703 이상, Windows 11 | `PerMonitorV2`로 그린다.                                                                                                                                                                              |
| Windows 10 1709 미만             | 감시 스레드의 EcoQoS 힌트가 무시된다. 백그라운드 우선순위는 그대로 쓴다.                                                                                                                              |
| Windows 11 24H2 이상             | 절전 상태를 `GUID_ENERGY_SAVER_STATUS`로 받는다(전원 연결 중 에너지 절약 포함). 이전 버전은 `GUID_POWER_SAVING_STATUS`(배터리 절약)로 받는다. 둘 중 하나라도 켜지면 춤을 0.36초마다 한 번으로 줄인다. |
| ARM64 PC                         | ARM64 빌드를 쓴다. Windows 10 on ARM은 x64 실행 파일을 에뮬레이션하지 못한다(Windows 11 on ARM은 가능하지만 느리다). 배포 때 x64와 ARM64를 따로 낸다.                                                 |
| S 모드                           | 서명되지 않은 실행 파일은 실행되지 않는다. 코드 서명은 1차 범위 밖이다.                                                                                                                               |

실패·복구 경우:

- 기록 폴더가 없거나 읽을 수 없으면 해당 폴더만 건너뛰고 앱은 계속 실행한다.
- 폴더는 있지만 변경 감시(`ReadDirectoryChangesW`)를 열 수 없거나(일부 네트워크·동기화 폴더) 감시가 끊기면, 그 폴더만 30초마다 새로 붙은 줄을 읽는다. 지난 기록을 기준점으로 다시 잡지 않으므로 그 사이 토큰을 잃지 않는다.
- 세이브 쓰기가 실패하면 이전 파일을 그대로 두고, 진행은 메모리에 둔 채 30초 뒤 다시 쓴다(macOS는 저장 실패 시 상태를 공개하지 않는다. Windows는 UI를 막지 않으려고 이렇게 다르게 한다).

Non-goals (1차에서 하지 않는다):

- 배틀·조우·라운지·가방·PC·교환·체육관 등 게임 화면 전체
- macOS 세이브와의 호환·이동, 온라인 계정·동기화
- 자동 업데이트, 설치 프로그램, 코드 서명(제품 분석 전송은 [Windows 제품 분석](2026-12-14-windows-analytics.md)이 2026-12-14에 범위로 옮겼다)
- WSL 안에서 실행하는 에이전트 기록 추적
- 진화와 기술 습득. 레벨만 오르고 종은 바뀌지 않는다(2차에서 다룬다).
- 춤의 기울기(macOS 4도 회전)와 부드러운 흔들림. 회전은 매 프레임 그림을 다시 그려야 한다. 창을 옮기는 것도 한 번마다 커널·합성 비용이 들어, VM 측정(2026-12-08)에서 초당 15번 옮기는 부드러운 흔들림이 코어 하나의 2.6%를 썼다. 그래서 macOS와 같은 0.36초 박자에 맞춰 0.18초마다 위·아래 두 자리만 오가는 픽셀아트식 콩콩 뛰기로 한다(초당 약 5.5번 이동).
- 펫 모양 트레이 아이콘. 1차는 Windows 기본 앱 아이콘을 쓴다.
- 실행 중인 다른 프로세스의 환경 변수 읽기(macOS의 에이전트 홈 탐색). 앱 자신의 환경 변수만 본다.
- Claude Desktop·Codex Desktop 앱의 전면 활성 신호

## Constraints and open decisions

제약:

- 원본 대화 본문을 저장·전송하지 않는다. 토큰 수와 활동 판정에 필요한 필드만 읽는다(AGENTS.md의 로컬 처리 원칙).
- 1차는 네트워크 접근이 전혀 없다.
- 게임 규칙의 정본은 macOS Swift 코드다. Windows는 같은 규칙을 Rust로 다시 구현하므로, 공식·파서는 macOS 테스트와 같은 고정 입력으로 결과를 대조한다.
- 스프라이트는 `private-assets` 서브모듈의 원본을 쓴다. 새 그림을 만들지 않는다. 원본이 없으면 보고하고 묻는다.
- 루트 Make 타깃(`windows-check` 등)으로 실행하고 별도 오케스트레이터를 두지 않는다. 루트 CI는 `apps/windows/**` 변경 때만 Windows 작업을 돌린다.

결정(2026-12-06 제안대로 확정):

- **D1. 언어**: 효율이 최우선이므로 Rust로 정했다([ADR-0003](../adr/0003-windows-app-language.md)). C#(.NET 8 WinForms)은 개발은 더 쉽지만 CLR·GC 때문에 메모리 기준(대기 20 MB)을 맞추기 어렵다.
- **D2. 세이브 봉인**: macOS는 `LocalSaveCipher`로 세이브를 봉인하고 키 운영은 저장소 밖 문서에 있다. Windows 1차는 평문 JSON과 Windows DPAPI(`CryptProtectData`, 같은 사용자만 해제) 중 무엇을 쓸지 정해야 한다. DPAPI로 정했다. Windows 세이브는 그 사용자 계정에서만 열린다. 추가 의존성이 없고 키를 따로 관리하지 않는다.
- **D3. 펫 표시 크기와 모션 범위**: macOS의 대기·걷기·춤 모션 중 무엇을 1차에 넣을지 정한다. 대기와 춤 두 가지로 정했다. 걷기는 창 위치를 계속 옮겨 깨움과 합성 비용이 늘어나므로 뺀다.
- **D4. 스타터 선택 UI**: 처음에는 네이티브 대화상자(버튼 3개)로 정했다. 2026-12-12 사용자 결정("macOS 가방 화면으로")으로 macOS 가방 화면을 Win32로 옮긴다(범위 4). 가방 그림·볼 모양은 macOS 코드가 정본이고, Windows는 같은 도형을 소프트웨어로 그린 뒤 macOS 렌더와 픽셀로 대조한다. 가방 화면의 30fps 타이머는 그 창이 떠 있는 동안만 쓰고, 바탕화면의 작은 가방은 한 번만 그린다(macOS의 둥실 떠오름은 쉬는 동안 깨움 0회 원칙 때문에 뺀다).
- **D5. 경로 이름**: 사용자 요청의 "window" 경로는 macOS와 맞춰 `apps/windows`로 정했다.

## Evidence and completion

- Targeted checks and acceptance evidence: Mac에서 `cargo test`(토큰 파서·성장 공식·세이브 복구)와 `cargo check --target x86_64-pc-windows-msvc`, Windows에서 실제 실행(창 투명·드래그·트레이·중복 실행)과 효율 수용 기준 측정(작업 관리자·`Get-Process`·WPR·`powercfg /energy`)
- Verification scope/date and skipped checks: 2026-12-06 S1~S6 코드 — Mac에서 `make windows-check` 통과(코어 테스트 22개, 호스트·Windows 대상 clippy `-D warnings`, 실제 스타터 스프라이트 디코딩). 2026-12-08 Windows 11 Pro ARM64 VM(UTM, GPU 가속 없음)에서 `functional-check.ps1`·`soak.ps1`로 창·트레이·스타터·춤·드래그·세이브·탐색기 재시작을 확인했다([QA](../qa/2026-12-08-windows-vm-check.md)). 효율은 메모리(작업 집합 12.8 MB)와 대기 CPU(0.092%)를 만족했고, 춤 중 CPU는 1.6%로 1% 기준에 못 미쳤다. 2026-12-09 Windows 10 Pro 22H2 x64 에뮬레이션 VM에서 x64 빌드로 같은 기능·soak를 통과했다(CPU 수치는 에뮬레이션이라 제외). 배터리·절전·화면 꺼짐·잠금·실기기와 Windows 10 1507~21H2는 재지 않았다. 실기기에서 재기 전에는 춤 중 CPU 기준을 만족했다고 보지 않는다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/architecture/monorepo.md` 앱 목록, `scripts/verify-repository-layout.sh`, CI `windows` 작업, `make windows-check`, [ADR-0003](../adr/0003-windows-app-language.md)(언어와 macOS 전환 검토)을 갱신했다.
- Unresolved follow-ups and their active destination: S2~S6은 [체크리스트](../plans/2026-12-06-windows-app.md). 2차 범위(진화·조우·배틀)는 1차 검증 뒤 새 spec에서 다룬다.
