# PokeAIlday Windows

Windows 10/11(x64·ARM64)용 데스크톱 펫이다. Rust + Win32 API(`windows-sys`)로 만든다.

- 범위·효율 기준: [Windows 앱 1차 명세](../../docs/specs/2026-12-06-windows-app.md)
- 진행 상황: [구현 체크리스트](../../docs/plans/2026-12-06-windows-app.md)
- 언어 결정: [ADR-0003](../../docs/adr/0003-windows-app-language.md)

메모리·CPU·배터리 효율이 기능보다 우선한다. 구현 전에 명세의 "효율 원칙"을 먼저 읽는다.

## 구조

- `src/lib.rs`: OS와 무관한 코어(`growth` 성장 v3, `usage` 토큰 읽기, `save` 세이브). 어느 OS에서나 테스트한다.
- `src/app/`: Win32 셸. `mod.rs`(창·트레이·전원·타이머, UI 스레드), `watch.rs`(기록 감시 스레드), `saver.rs`(세이브 스레드). Windows에서만 동작한다.
- `scripts/soak.ps1`: Windows에서 응답 없음·누수·CPU를 재는 검사.

병목·누수·응답 없음 규칙: [AGENTS.md](AGENTS.md).

## 실행 (Windows)

```powershell
cargo build --release
$env:POKEAILDAY_ASSETS = "..\..\private-assets\apps\macos\Projects\App\Resources\PokemonSprites"  # 저장소 안에서는 자동으로 찾는다
target\release\pokeailday.exe          # 다시 실행하면 기존 펫을 보인다
target\release\pokeailday.exe --quit   # 저장하고 종료
pwsh scripts\soak.ps1 -Exe target\release\pokeailday.exe -Assets $env:POKEAILDAY_ASSETS
```

## Mac에서 빌드하고 무료 VM에서 실행

Apple Silicon Mac에서는 Windows 11 ARM VM에서 실행한다. 모두 무료 도구다.

1. Mac 도구(처음 한 번): `rustup target add aarch64-pc-windows-msvc && cargo install --locked cargo-xwin`. `cargo-xwin`은 첫 빌드 때 Microsoft CRT·SDK를 받는다.
2. 루트에서 `make windows-build`: `apps/windows/dist/`에 `pokeailday.exe`(ARM64, CRT 정적 링크라 재배포 패키지 불필요), `PokemonSprites/`, `soak.ps1`을 모은다. `dist/`는 Git에 넣지 않는다.
3. VM: [UTM](https://mac.getutm.app)에 Windows 11 ARM을 설치한다. ISO는 CrystalFetch로 Microsoft에서 받고, 라이선스는 무료 Windows Insider Program을 쓴다. 메모리 6 GB, 디스크 64 GB면 충분하다.
4. UTM 공유 폴더를 `apps/windows/dist`로 지정한다. VM 안에서는 공유 폴더를 로컬 폴더(예: `C:\pet`)로 복사해 실행한다. 네트워크 경로에서 실행하면 느리고 SmartScreen이 막을 수 있다. 서명하지 않은 exe라 처음 한 번은 "추가 정보 → 실행"을 누른다.

```powershell
robocopy \\Mac\dist C:\pet /MIR     # 공유 폴더 이름은 UTM 설정에 따른다
C:\pet\pokeailday.exe
pwsh C:\pet\soak.ps1 -Exe C:\pet\pokeailday.exe -Assets C:\pet\PokemonSprites
```

VM 수치(CPU·메모리)는 실기기 근사치이고, 배터리·절전 동작은 VM에서 재현되지 않는다. QA 기록에 VM에서 쟀다고 적는다. Claude Code·Codex를 VM에서 쓰지 않으면 `%USERPROFILE%\.claude\projects\<폴더>\<파일>.jsonl`에 줄을 직접 추가해 춤과 성장을 본다.

## 확인

```sh
make windows-check   # 루트에서: cargo test + clippy + Windows 대상 cargo check
```

Mac에서 처음 쓸 때는 `brew install rustup && rustup default stable && rustup target add x86_64-pc-windows-msvc`로 도구를 설치한다. 릴리스 빌드는 Windows에서 `cargo build --release`로 만든다.
