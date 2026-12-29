# PokeAIlday Windows

Windows 10/11(x64·ARM64)용 데스크톱 펫이다. Rust + Win32 API(`windows-sys`)로 만든다.

- 범위·효율 기준: [Windows 앱 1차 명세](../../docs/specs/2026-12-06-windows-app.md)
- 진행 상황: [구현 체크리스트](../../docs/plans/2026-12-06-windows-app.md)
- 언어 결정: [ADR-0003](../../docs/adr/0003-windows-app-language.md)

메모리·CPU·배터리 효율이 기능보다 우선한다. 구현 전에 명세의 "효율 원칙"을 먼저 읽는다.

## 모험 표창장

대표 펫이 있으면 펫이나 작업 표시줄의 트레이 아이콘을 우클릭해 **모험 카드 저장…**을 선택한다. 저장할 위치를 고르면 대표 펫의 종과 레벨, 도감 등록 수, 성도·관동 배지 16칸, 사천왕 승리 인원과 목호·실버·그린·레드의 도전 기록이 1200×630 PNG에 담긴다. 만나지 않은 상대는 가린다. 트레이너 이름·별명·작업 내역은 넣지 않으며 자동 게시하지 않는다.

## 구조

- `src/lib.rs`: OS와 무관한 코어(`growth` 성장 v3, `usage` 토큰 읽기, `save` 세이브). 어느 OS에서나 테스트한다.
- `src/app/`: Win32 셸. `mod.rs`(창·트레이·전원·타이머, UI 스레드), `watch.rs`(기록 감시 스레드), `saver.rs`(세이브 스레드). Windows에서만 동작한다.
- `scripts/soak.ps1`: Windows에서 응답 없음·누수·CPU를 재는 검사.

병목·누수·응답 없음 규칙: [AGENTS.md](AGENTS.md).

## 시험판 다운로드

[개발 다운로드 빌드](../../docs/operations/windows-dev-download.md)는 `make windows-dev-dist`로 만든다. 해당 CPU용 `pokeailday.exe`만 실행하면 된다. 메뉴는 Ctrl+0으로 화면에 맞는 기본 크기로 돌아간다. 새 게임의 펫은 75%로 시작하며 이전에 저장한 크기는 유지한다.

## 개발용 실행 (Windows)

```powershell
cargo build --release
$env:POKEAILDAY_ASSETS = "..\..\private-assets\apps\macos\Projects\App\Resources\PokemonSprites"  # 저장소 안에서는 자동으로 찾는다
target\release\pokeailday.exe          # 다시 실행하면 기존 펫을 보인다
target\release\pokeailday.exe --quit   # 저장하고 종료
pwsh scripts\soak.ps1 -Exe target\release\pokeailday.exe -Assets $env:POKEAILDAY_ASSETS
```

## Mac에서 빌드하고 무료 VM에서 실행

Apple Silicon Mac에서는 Windows 11 ARM VM에서 실행한다. 모두 무료 도구이고, 2026-12-08에 이 순서로 확인했다([QA 기록](../../docs/qa/2026-12-08-windows-vm-check.md)).

1. Mac 도구(처음 한 번): `rustup target add aarch64-pc-windows-msvc && cargo install --locked cargo-xwin && brew install --cask utm`. `cargo-xwin`은 첫 빌드 때 Microsoft CRT·SDK를 받는다.
2. 루트에서 `make windows-build`: `apps/windows/dist/`에 `pokeailday.exe`(ARM64, CRT 정적 링크라 재배포 패키지 불필요), `PokemonSprites/`, 첫 실행 가방 화면의 글꼴 `Fonts/`(Galmuri, OFL), 게임 패널이 쓰는 HGSS 그림 폴더(배틀·가방·이름 입력·진화 등, 목록은 루트 `Makefile`의 `windows-build`), `soak.ps1`을 모은다. `dist/`는 Git에 넣지 않는다.
3. 받을 것: Microsoft [Windows 11 Arm64 다운로드](https://www.microsoft.com/software-download/windows11arm64) 페이지의 ISO(브라우저에서 받는다. 스크립트 요청은 거부된다), UTM 게스트 도구 ISO(`https://getutm.app/downloads/utm-guest-tools-latest.iso`).
4. `apps/windows/scripts/vm/make-payload.sh <게스트 도구 ISO> <폴더>`로 `payload.iso`를 만든다. 무인 설치 파일(한국어, 로컬 계정 `pet`, 자동 로그인, 제품 키 없이 설치해 정품 인증은 하지 않음), 첫 로그인 준비 스크립트, 게스트 도구, 펫과 검사 스크립트가 들어 있다.
5. UTM에서 새 VM을 만든다: Windows, ARM64, 메모리 6 GB, CPU 4, TPM·UEFI, NVMe 디스크 64 GB, USB 드라이브 두 개(Windows ISO, `payload.iso`). 켜고 "Press any key to boot from CD"에서 키를 누르면 약 20분 뒤 바탕화면에 `pet`으로 로그인되고 `C:\pet`에 파일이 놓인다.
6. VM 안 PowerShell(관리자 아님)에서 검사한다. 서명하지 않은 exe라 SmartScreen이 막으면 "추가 정보 → 실행"을 누른다.

```powershell
powershell -ExecutionPolicy Bypass -File C:\pet\functional-check.ps1   # 결과·스크린샷: C:\pet\out
powershell -ExecutionPolicy Bypass -File C:\pet\soak.ps1 -Exe C:\pet\pokeailday.exe -Assets C:\pet\PokemonSprites
```

`functional-check.ps1`은 이 사용자의 PokeAIlday 세이브와 `~/.claude`를 지우고 시작하므로 테스트 VM에서만 쓴다. 트레이 메뉴 글자는 UI Automation으로 읽히지 않아 `03-tray-menu.png`로 확인한다. VM 수치(CPU·메모리)는 GPU 가속이 없는 VM의 값이라 실기기보다 높게 나올 수 있고, 배터리·절전 동작은 VM에서 재현되지 않는다. QA 기록에 VM에서 쟀다고 적는다.

## 확인

```sh
make windows-check   # 루트에서: cargo test + clippy + Windows 대상 cargo check
```

Mac에서 처음 쓸 때는 `brew install rustup && rustup default stable && rustup target add x86_64-pc-windows-msvc`로 도구를 설치한다. 릴리스 빌드는 Windows에서 `cargo build --release`로 만든다.
