# GitHub 프로필 펫 전용 브랜치

Status: Implemented (실제 GitHub 게시와 Windows 실행 확인 남음)
Approval: 2027-01-01 사용자 요청으로 전용 브랜치와 기존 연결 자동 전환을 승인했다.
Current contract: [프로필 가이드](../guides/github-profile-pet.md), [macOS 런타임](../architecture/macos-runtime.md). 기존 [게시 명세](2026-12-21-github-readme-pet-gif.md)의 저장 위치와 자동 반영 시 README 처리만 대체한다.

- [x] macOS와 Windows에서 프로필 저장소의 기본 브랜치와 다른 `pokeailday` 브랜치를 만든다. 앱 표식이 없는 동명 브랜치는 건드리지 않는다. 빈 저장소는 최초 연결 때 README로 초기화한다.
- [x] GIF 게시 성공 후 기본 브랜치 README의 앱 블록 안에서 기존 상대 경로만 raw URL로 바꾼다. 위치, 폭, 사용자 문구, 기기 소유권을 보존한다. 삭제한 블록은 자동 복구하지 않는다. 실패 시 재시도해도 같은 파일을 중복 커밋하지 않는다.
- [x] 자동 반영 중인 기기는 펫이 같아도 업데이트 후 한 번 확인한다. 꺼 둔 기기는 수동 반영 또는 다시 켤 때 전환한다. 이후 GIF만 전용 브랜치에서 갱신한다.
- [x] 이전 GIF와 이력은 전환 과정에서 삭제하지 않는다. 사용자가 제거할 때 두 위치의 펫 파일과 README 블록을 정리하며 브랜치는 삭제하지 않는다. 수동 GIF 내보내기는 기존 상대 경로를 쓴다.
- [x] 양쪽 모의 GitHub 테스트와 빌드 결과, 실제 계정·Windows 측정 한계를 기록한다.

## 2027-01-01 검증

- macOS에서 GitHubProfilePet 37개와 GameSyncClientTests의 GitHubPetCoordinatorTests 33개가 통과했다.
- Windows 코드는 `make windows-check`로 호스트 테스트 672개가 통과했고 성능 측정 2개는 기본 제외됐다. 호스트와 Windows x64 대상 Clippy가 통과했다. 실행 가능한 Windows VM을 찾지 못해 `soak.ps1`의 응답 시간, 메모리, 핸들, CPU는 측정하지 못했다.
- 양쪽에서 모의 GitHub로 빈 저장소, 기존 블록 전환, 같은 이름의 브랜치 충돌, README 실패 후 재시도와 중복 커밋 방지를 확인했다. 이전 로컬 상태에서 같은 버전과 같은 펫으로 시작해도 자동 반영을 켠 경우에만 한 번 게시했다. 실제 계정 쓰기와 프로필 이미지 표시는 검증하지 않았다.
