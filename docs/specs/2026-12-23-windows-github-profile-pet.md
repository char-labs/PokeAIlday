# Change spec: Windows에서 GitHub 프로필에 대표 펫 올리기

Status: Implementing
Owner: char-yb
Approval: 2026-12-23 사용자 "GitHub 프로필 펫도 진행해".
Current contract: [macOS 명세](2026-12-21-github-readme-pet-gif.md)의 1~5절. 규칙, 문구, 화면 구성, 저장소에 쓰는 내용은 그대로 따른다. 이 문서는 Windows에서 다른 점만 적는다.

## Windows에서 다른 점

1. **GIF**: `src/github/gif.rs`가 직접 만든다. GIF 압축(LZW)은 짧아서 새 의존성을 두지 않는다. 프레임은 데스크톱 펫과 같은 값(걷기 30 pt/s, 점프 28 pt, 들썩임 6 pt, 기울기 4도)을 쓰고, 움직인 부분만 담는다. macOS가 만든 파일과 바이트가 같지는 않다.
2. **토큰**: DPAPI(현재 Windows 사용자)로 암호화해 `%LOCALAPPDATA%\PokeAIlday\github-pet\tokens.dat`에 둔다. 로그인 이름, 마지막 반영, 자동 반영, 크기, 미니 펫, 임의 기기 ID는 같은 폴더의 `state.json`에 둔다.
3. **통신**: `app/net.rs`의 WinHTTP. 작업 스레드 하나가 GitHub 호출, GIF 만들기, 1분 대기를 모두 맡고 UI 스레드는 기다리지 않는다. 할 일이 없으면 스레드는 메시지만 기다린다.
4. **연결 복구**: `NotifyIpInterfaceChange`로 네트워크가 바뀐 것을 안다. 실패한 반영은 macOS처럼 1분 간격으로 3번까지만 다시 한다. 멈춘 뒤 네트워크가 바뀌면, 연결 문제로 실패했을 때만 새로 시도한다. 쓰기 권한이 없어 실패하면 다시 하지 않는다.
5. **소유 줄**: README의 `<!-- pokeailday-pet:mac <ID> -->`는 macOS 앱과 서로 알아보도록 이름을 바꾸지 않는다. Mac과 Windows 중 마지막에 연결한 기기만 자동 반영한다. Windows의 안내는 "다른 기기에서 연결해서 자동 반영을 껐어요."다.
6. **큰 README**: 1 MB가 넘는 README는 GitHub이 내용을 돌려주지 않는다. 이때와 UTF-8이 아닌 README는 고치지 않고 실패로 처리한다. 빈 파일로 보고 덮어쓰는 일을 막는다.
7. **데이터 초기화**: 토큰과 `state.json`도 지운다. 프로필의 GIF와 GitHub의 앱 설치는 남는다.
8. **Client ID**: 빌드할 때 환경 변수 `POKEAILDAY_GITHUB_APP_CLIENT_ID`로 넣고 Git에 두지 않는다. 비어 있으면 **GIF로 저장**만 보인다.

9. **메뉴로 열기**: 펫 우클릭 메뉴와 트레이 메뉴의 **GitHub 프로필에 펫 올리기**는 메인 메뉴, 설정, 트레이너 카드, 배지 화면에서 펫 화면으로 옮겨 간다. 배틀처럼 진행 중인 화면은 닫지 않고 패널만 연다.
10. **첫 반영 실패**: 연결 직후 첫 반영이 실패하면 다음 자동 재시도가 README 블록까지 넣는다. macOS는 이때 GIF만 올린다.
11. **앱 설치 확인**: 설치가 필요하면 5초마다 확인하고 10분이 지나면 멈춘다. 확인하는 동안에만 작업 스레드가 깨어난다.
12. **마지막 반영 시각**: 앱 언어에 맞는 Windows의 짧은 날짜·시각 형식을 쓴다.
13. **분석**: [macOS 이벤트](2026-12-23-github-pet-analytics.md)와 이름·값이 같다. **다시 확인**을 눌러도 같은 단계가 남아 있으면 `github_pet_setup_needed`를 다시 기록하지 않는다.

## 사생활

사용자가 **GitHub 연결**을 누르기 전에는 이 기능이 네트워크를 쓰지 않는다. 보내는 것은 GIF와 README 블록뿐이다.

## 검증

- 단위 테스트(2026-12-23 통과, `cargo test` 616개): README 블록(macOS 테스트와 같은 경우), 기기 코드 응답, 토큰 갱신, 게시·충돌·소유권, 1분 대기, GIF 구조·크기·압축 풀기, 화면의 단추 구성과 넘침(한국어·영어).
- x64·ARM64 실행 파일 링크, Windows 대상 clippy(2026-12-23 통과).
- 그림 확인: 모든 상태의 화면(한국어·영어)과 리자몽·피카츄·루기아·롱스톤 GIF. 2배 GIF는 0.9~1.8 MB로 3 MB 한도 안이다.
- 남은 확인: 실제 GitHub 계정으로 연결·게시·제거, Windows 실행 화면과 저장 창. Windows 측정 남음.
