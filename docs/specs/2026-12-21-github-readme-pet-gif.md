# Change spec: GitHub 프로필 README에 대표 펫 자동 반영

Status: Approved (2026-12-21, 구현 전)
Owner: char-yb
Approval: 2026-12-21 사용자: "GitAnimals처럼 README에 본인 대표펫을 직접 뛰어다니고 점프하는 것, 기존 AI 작업 시 활동하는 것처럼 보여주는 게 목적". 질문에 춤은 실제 상태가 아닌 연출용 반복, 공개 그림은 지금 펫 스프라이트 그대로("사용자들이 재밌어 할만한 영역에 추천안대로")로 답했다. 이어 "사용자 허들이 최대한 없게, 본인 대표 펫이 싱크되어서 README에 자동으로 반영되어야해", "GitHub App 방식으로 진행해"로 범위를 자동 게시까지 넓혔다. "레벨 반영도 해줘. (경험치 반영은 없어도 돼)"로 승인했다.
Current contract: [진행·성장](../domain/progression.md) (작업 중 펫 반응), [macOS 조작](../guides/macos-controls.md) (펫 메뉴), [macOS 런타임](../architecture/macos-runtime.md)
Related plan: [구현 계획](../plans/2026-12-21-github-readme-pet.md)
User guide: [GitHub 프로필에 펫 올리기](../guides/github-profile-pet.md)
Background: Obsidian `projects/PokeAIlday/GitHub 프로필 대표 펫 공유 설계.md` (2026-12-11 기획 초안)

## 변경과 수용 기준

GitHub 프로필 README에 PokeAIlday에서 키운 대표 펫이 걷고, 뛰고, AI 작업 중처럼 춤추는 GIF를 띄운다. 처음 한 번 GitHub에 연결하면 이후로는 대표 펫이 바뀔 때 앱이 알아서 GIF를 바꾼다. 방문자가 이미지를 누르면 pokeailday.com으로 간다.

### 1. GIF

1. 펫: 파티 1번. 기절했어도 기절하지 않은 모습으로 그린다. 이로치면 이로치 그림, 일반 크기 펫(미니 펫 설정과 무관).
2. 펫 아래에 앱과 같은 이름표(종 이름, 레벨)가 펫과 함께 움직인다. 별명은 넣지 않는다. 이름표 언어는 앱 언어를 따른다.
3. 배경은 투명해서 GitHub 밝은 테마와 어두운 테마 모두에 녹는다.
4. 한 바퀴 순서: 왼쪽에서 오른쪽으로 걷기, 앞쪽(2초 안)에서 점프, 걷기, 오른쪽 끝에서 돌아서서 약 2초 춤, 왼쪽으로 걷기, 점프, 왼쪽 끝에서 돌아서서 처음 자세. 걷는 동안에도 AI 작업 중인 데스크톱 펫처럼 위아래로 들썩이고, 점프하는 동안만 멈춘다(2026-12-22 사용자: "위아래로 춤추며 걷는게 gif에 적용이 안되네"). 한 바퀴 길이는 들썩임 주기의 정수배다. 무한 반복하고 마지막 프레임 다음이 첫 프레임과 이어진다.
5. 방향 뒤집기, 점프 찌그러짐, 춤 높이와 기울기는 데스크톱 펫과 같은 값(`DesktopPetLayout.mirrorsSprite`, `PetJump`, `DesktopPetLayout.bounce`/`tilt`, 0.36초 주기)을 쓴다. 원작 1픽셀은 GIF의 정수 픽셀로만 그린다.
6. "동작 줄이기" 설정과 무관하게 움직이는 GIF를 만든다(방문자가 보는 그림이다).
6-1. GitHub 창의 **미니 펫** 스위치를 켜면 GIF는 데스크톱 미니 펫과 같은 HGSS 아이콘(이로치면 이로치 아이콘)으로 걷고, 들썩임 높이는 절반이다. 기본은 꺼짐이고 데스크톱 펫의 미니 설정과 따로 저장한다. 연결된 상태에서 바꾸면 이름과 레벨이 같아도 자동 반영으로 다시 올리고, **GIF로 저장**에도 같은 선택이 쓰인다(2026-12-22 사용자: "UI에서 사용자가 미니펫 모드로 펫을 README에 올릴 수 있도록 해줘").
7. README 본문 폭(약 830px) 안에서 펫이 또렷한 정수 배율을 쓴다. 프레임 간격은 0.03초(초당 약 33장)로 데스크톱 펫(초당 30장)처럼 끊김 없이 움직이고, 들썩임 한 번이 12장이다(2026-12-22 사용자: "프레임이 너무 끊겨서"; 초당 10장은 끊겨 보였다). 브라우저가 0.02초보다 짧은 간격을 0.1초로 늘리므로 더 줄이지 않는다. 파일은 가장 큰 첫 프레임(갸라도스)에서도 3 MB 아래다(초당 10장일 때 1 MB 목표를 부드러움 때문에 올렸다).

### 2. 처음 연결

1. 펫 메뉴(우클릭, 설정, 메뉴 막대가 같은 `PetMenuItem`)에 **GitHub 프로필에 펫 올리기**를 둔다. 파티가 비어 있으면 보이지 않는다.
2. 누르면 GitHub 화면이 열린다. 움직이는 미리보기, 올라갈 곳(`<아이디>/<아이디>` 저장소의 `pokeailday-pet.gif`와 `README.md`), 공개되는 정보(펫 그림, 종 이름, 레벨, 이로치 여부), 대표 펫이 바뀌면 앱이 커밋을 만든다는 안내를 보인다. 버튼은 **GitHub 연결**과 **GIF로 저장**.
3. **GitHub 연결**: 기기 코드 로그인(Device Flow)을 시작한다. 코드를 화면에 크게 보이고 클립보드에 넣은 뒤 `https://github.com/login/device`를 연다. 사용자가 브라우저에서 승인하면 앱이 알아챈다(GitHub이 알려 준 간격으로 확인, `slow_down`이면 간격을 늘린다). 코드가 만료되거나 사용자가 거절하면 이유를 보이고 다시 시작할 수 있게 한다.
4. 로그인 뒤 앱은 `<아이디>/<아이디>` 저장소에 PokeAIlday 앱이 설치됐는지 본다.
   - 저장소가 없으면 "프로필 저장소가 없어요"와 함께 GitHub 새 저장소 화면을 연다(이름 미리 채우기는 구현 때 확인).
   - 앱이 그 저장소에 설치되지 않았으면 설치 화면(`https://github.com/apps/<앱 이름>/installations/new`)을 연다.
   - 사용자가 앱으로 돌아오면(앱 활성화) 다시 확인한다. **다시 확인** 버튼도 둔다.
5. 확인되면 바로 처음 게시를 한다(3절). 끝나면 **내 프로필 보기**를 보인다.

### 3. 게시

1. `pokeailday-pet.gif`를 저장소 맨 위 폴더에 올린다(Contents API, 있으면 `sha`로 덮어쓰기).
2. 처음 연결과 **지금 반영** 때 `README.md`에 아래 블록이 없으면 맨 위에 넣는다. 자동 반영은 GIF만 바꾼다(사용자가 블록을 지웠으면 되살리지 않는다). README가 없으면 블록만으로 만든다. 블록이 이미 있으면 README는 건드리지 않는다(사용자가 블록을 옮겨도 그 자리를 지킨다). 다른 내용은 한 글자도 바꾸지 않는다.

   ```markdown
   <!-- pokeailday-pet:start -->
   [![PokeAIlday에서 키우는 내 대표 펫](./pokeailday-pet.gif)](https://pokeailday.com/#github-pet)
   <!-- pokeailday-pet:end -->
   ```

   영어 앱이면 대체 텍스트는 "My PokeAIlday pet".
3. 다른 곳에서 바뀌어 `sha`가 어긋나면(409/422) 최신 내용을 다시 읽어 한 번 더 한다. 그래도 안 되면 다음 반영 때 다시 한다.
4. 커밋 메시지는 `chore: update PokeAIlday pet`. 작성자는 사용자 기여 그래프에 세지 않도록 PokeAIlday 앱의 봇 주소로 둔다.

### 4. 자동 반영

1. 게임이 저장될 때(`LocalGameSaveStore.save`) 파티 1번의 공개 상태(모습 이름, 이로치, 레벨, 언어)를 마지막으로 올린 상태와 비교한다.
2. 공개 상태(대표 교체, 진화, 이로치, 레벨)가 바뀌면 1분 동안 더 바뀌지 않을 때 올린다. 1분 안에 여러 번 바뀌면 마지막 상태 하나만 올린다. 경험치는 공개 상태가 아니라서 올리지 않는다.
3. 오프라인이거나 앱이 꺼져 있던 동안의 변경은 앱 시작 때와 연결이 돌아왔을 때 마지막 상태만 올린다. 같은 상태면 커밋하지 않는다.
4. 액세스 토큰(8시간)이 만료되면 갱신 토큰으로 조용히 바꾼다. 갱신 토큰(6개월)도 끝났거나 앱 설치가 지워졌으면 자동 반영을 멈추고 GitHub 화면에 "GitHub 연결이 끊겼어요. 다시 연결해 주세요."를 보인다. 프로필에는 마지막 GIF가 그대로 남는다.
5. 실패는 사용자를 방해하지 않는다(알림 없음). GitHub 화면에 마지막 반영 시각과 마지막 실패 이유를 보인다.

### 5. 연결 뒤 GitHub 화면

- 연결된 아이디, 마지막 반영 시각, 미리보기.
- **지금 반영**, **자동 반영 끄기/켜기**, **GIF로 저장**(파일로 받기, README 코드 복사), **프로필에서 제거**(README 블록과 GIF를 지운다. Git 기록에는 남는다고 안내), **연결 해제**(Keychain의 토큰을 지우고 GitHub 설치 관리 페이지 링크를 보인다).

### 6. 웹 사용 가이드

2026-12-21 사용자 요청("웹 페이지(pokeailday.com)에도 사용 가이드를 이해하기 쉽고 장황하지 않게 작성하여 UI도 추가 작업해줘. 기존 디자인시스템을 사용해야해", 위치는 랜딩 섹션으로 답함). 랜딩의 가이드 섹션 다음에 `#github-pet` 섹션을 둔다. 걷는 펫이 들어간 README 미리보기와 짧은 세 단계(메뉴에서 연결, 코드 붙여 넣기, 저장소 고르기), 그다음은 자동이라는 한 줄, 공개되는 정보를 한·영으로 보인다. 기존 `apps/web/DESIGN.md` 규칙을 따르고 정적 페이지로만 만든다(서버 없음). 앱에 기능이 나오기 전에는 "다음 버전부터"로 표시한다. README 블록의 링크는 `https://pokeailday.com/#github-pet`이다.

### 비목표

경험치 표시, README 편집기(위치, 제목, 문구 바꾸기), 첫 진화 뒤 먼저 제안하기, 별명 표시, 정적 PNG, 실제 작업 상태 반영(작업 시간이 밖에 드러난다), PokeAIlday 서버를 거치는 방식, 이용 분석 이벤트.

## 제약과 남은 결정

- 사생활: GitHub로 보내는 것은 GIF와 README 블록뿐이다. 토큰 사용량, 작업 상태, 세이브, 로그는 보내지 않는다. 앱이 처음으로 사용자 콘텐츠를 외부에 쓰는 기능이므로 사용자가 **GitHub 연결**을 누르기 전에는 네트워크를 쓰지 않는다. 런타임 문서와 공개 개인정보 설명에 이 예외를 적는다.
- 인증: GitHub App 사용자 토큰을 기기 코드 로그인으로 받는다. 클라이언트 시크릿과 개인 키는 앱에 넣지 않는다(기기 코드로 받은 토큰은 시크릿 없이 갱신된다). 토큰은 macOS Keychain에 둔다.
- Client ID는 git에 올리지 않는다(2026-12-21 사용자 요청). Mixpanel 토큰과 같은 방식으로 빌드 설정 `POKEAILDAY_GITHUB_APP_CLIENT_ID`를 Git 제외 파일 `build/owner-build.xcconfig`(배포 Mac은 `~/Library/Application Support/PokeAIlday-release/`)에서 받아 Info.plist에 넣는다. 값이 비어 있는 빌드는 **GitHub 연결** 대신 **GIF로 저장**만 보인다. 배포 전 점검이 운영 빌드에 값이 들어 있는지 확인한다.
- 권한: 앱이 쓸 수 있는 곳은 사용자가 설치 때 고른 저장소뿐이다. 앱은 그중 `<아이디>/<아이디>`에만 쓴다.
- 자산: 데스크톱 펫 스프라이트(`PokemonSprites/*.png`)는 출처와 재배포 권리가 정리되지 않았다(`THIRD_PARTY_NOTICES.md`). 이미 공개 DMG에 있는 같은 그림을 쓰기로 사용자가 정했고, 고지 문서에 README GIF도 같은 자산을 담는다는 줄을 더한다. 출처 정리는 열린 과제다.
- 소유자 작업(구현 전에 필요): `char-labs`에 GitHub App 등록.
  - 이름 `PokeAIlday`, 홈페이지 `https://pokeailday.com/`
  - Enable Device Flow 켜기, Expire user authorization tokens 켜기
  - Callback URL 없음, Webhook 끄기
  - Repository permissions: Contents Read and write, Metadata Read-only. 나머지 없음
  - Where can this GitHub App be installed: Any account
  - 2026-12-21 등록 완료: slug `pokeailday`(App ID 6321548), Client ID는 git에 두지 않는다(아래 설정 참고), 권한 contents write와 metadata read 확인, 기기 코드 요청 응답 확인. 커밋 작성자는 `pokeailday[bot] <371698300+pokeailday[bot]@users.noreply.github.com>`.
- 구현 방향(제안): 데스크톱 펫 그림 코드를 시간, 방향, 점프를 받는 순수 뷰로 꺼내 프레임마다 `ImageRenderer`로 찍고 ImageIO(`CGImageDestination`)로 GIF를 묶는다. GitHub 호출은 `URLSession`. 새 의존성 없음.
- 문구는 한국어와 영어 `localization-*.json`에 더한다.

## 검증

- 단위 테스트
  - 렌더러: 루프 횟수 0, 한 바퀴 뒤 자세가 처음과 같음, 춤과 점프 프레임이 걷기와 다름, 프레임 간격 0.03초, 3 MB 아래.
  - README 블록: 없을 때 맨 위 삽입, 있을 때 그대로, README 없을 때 새로 만들기, 블록 밖 내용 바이트 보존.
  - 기기 코드 로그인 응답 처리: `authorization_pending`, `slow_down`, `expired_token`, `access_denied`. 토큰 갱신과 `bad_refresh_token`.
  - 반영 시점: 공개 상태 변경 뒤 1분, 1분 안 연속 변경은 하나로, 경험치만 바뀌면 생략, 같은 상태 생략, 오프라인 뒤 마지막 상태 하나.
- 실제 확인: 테스트용 GitHub 계정으로 처음 연결(프로필 저장소 있음, 없음), 게시, 진화 뒤 자동 반영, 토큰 만료 뒤 갱신, 제거, 연결 해제. 밝은 테마와 어두운 테마, 좁은 화면에서 GIF 보기.
