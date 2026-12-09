# Windows 앱 1차 구현 체크리스트

명세: [Windows 앱 1차](../specs/2026-12-06-windows-app.md) · 결정: [ADR-0003](../adr/0003-windows-app-language.md)

각 단계는 명세의 "효율 원칙"을 지켜야 끝난다. Mac에서는 `make windows-check`로 코어 테스트와 Windows 대상 clippy를 확인하고, 창·트레이·측정은 Windows에서 `scripts/soak.ps1`(CI)과 직접 실행으로 확인한다. 병목·누수·응답 없음 규칙은 [Windows 앱 지침](../../apps/windows/AGENTS.md)에 있다. "코드"는 Mac 검사까지, "확인"은 Windows 실행까지 끝난 상태다.

- [x] **S1 코어** (2026-12-06): `growth.rs`(성장 v3, macOS 테스트와 같은 입력), `usage.rs`(Claude·Codex JSONL 이어 읽기, 필요한 필드만 역직렬화), `save.rs`(원자적 쓰기·백업 복구·DPAPI), `make windows-check`, CI `windows` 작업
- [x] **S2 창과 트레이** (코드 2026-12-06, Windows 11 ARM64 VM 확인 2026-12-08 [QA](../qa/2026-12-08-windows-vm-check.md)): 레이어드 창(`WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST`), 드래그 이동과 위치 저장, 트레이 아이콘 메뉴(보이기/숨기기·종료), named mutex로 단일 실행과 기존 펫 보이기
- [x] **S3 스프라이트와 애니메이션** (코드 2026-12-06, Windows 11 ARM64 VM 확인 2026-12-08 [QA](../qa/2026-12-08-windows-vm-check.md); 그림은 한 번만 넘기고 춤은 창 이동만): `private-assets`의 원본 프레임을 미리 곱한 BGRA로 한 종만 디코딩, 프레임이 바뀔 때만 `UpdateLayeredWindow`, `SetCoalescableTimer`, 숨김·화면 꺼짐·세션 잠금 시 타이머 중지
- [x] **S4 기록 감시와 성장** (코드 2026-12-06, Windows 11 ARM64 VM 확인 2026-12-08 [QA](../qa/2026-12-08-windows-vm-check.md); 시작 시 크기만 기록, 세이브는 별도 스레드·30초 묶음): 작업 스레드 하나에서 `ReadDirectoryChangesW`, EcoQoS, 시작 시 기준점 스캔, 새 줄을 UI 스레드에 `PostMessageW`로 전달, XP 적립과 저장, 60초 대기 복귀 타이머(작업 중일 때만)
- [x] **S5 스타터 선택** (코드 2026-12-06, Windows 11 ARM64 VM 확인 2026-12-08 [QA](../qa/2026-12-08-windows-vm-check.md); comctl32 v6 매니페스트를 링커로 포함): 첫 실행에 `TaskDialogIndirect` 버튼 세 개
- [ ] **S6 배터리 모드와 측정** (전원 반영 코드 2026-12-06; VM soak 2026-12-08 [QA](../qa/2026-12-08-windows-vm-check.md): 메모리·대기 CPU 만족, 춤 CPU 1.6%로 1% 기준 미달. 실기기·배터리 측정 남음): `GUID_POWER_SAVING_STATUS`·배터리 전원에서 초당 4회 이하(춤은 0.36초마다 한 번), 명세의 효율 수용 기준을 Windows 11에서 측정해 `docs/qa/`에 기록
