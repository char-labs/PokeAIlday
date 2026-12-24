# Change spec: 웹 페이지 DS 두 화면 재구성과 밤 모드

Status: Implemented
Owner: char-yb
Approval: 2026-12-07 사용자 요청. "AI 슬롭들을 제거하고 해결해줘. 현재 디자인시스템을 활용한 디자인으로, 아예 페이지 모두 redesign", "라이트모드(default), 다크 모드 토글이나 스위치 형식으로 지원… 다크 모드 시 밤을 배경으로 하는 페이지", "dmg 다운로드를 macOS에 한정짓지말고, 나중에 Window도 다운받게 개발중이니 이 점 참고해서 디자인". 결정 페이지에서 세 구성 중 "DS 두 화면"을 골랐다. 지원 표 문구는 "채팅 앱도 지금 로직에서 토큰 추적이 가능하다면 그에 맞게 문구도 수정"으로 승인됐다.
Current contract: [웹 제품 계약](../../apps/web/PRODUCT.md), [웹 디자인](../../apps/web/DESIGN.md)

## Change and acceptance

1. 첫 화면 오른쪽은 펼친 DS다. 위 화면은 필드·고른 포켓몬·대사 창, 아래 화면은 포켓몬 6마리 고르기와 운영체제별 받기 칸이다. 색·Galmuri·잉크 테두리·이중 테두리 대화창은 기존 디자인 시스템 그대로 쓴다.
2. 받기 칸은 macOS(DMG 다운로드, 바로 받기)와 Windows(준비 중, 누를 수 없음)를 나란히 보여 준다. 아래 다운로드 칸도 같은 두 칸을 쓰고 Windows 안내 한 줄을 더한다. 헤더 다운로드 버튼은 이 칸(`#download`)으로 간다. 클릭 지표 위치는 `hero`·`guide`·`download_section`이다.
3. "Mac 전용"으로 읽히는 문구를 바꾼다: 소개 끝줄 "데스크톱에 사는 작은 동료", 설명 메타데이터, 공유 이미지 표기 "macOS · Windows 준비 중", 가이드 1단계 "설치 파일 받기". macOS 14 이상·Apple Silicon 및 Intel 같은 실제 지원 범위 표기는 유지한다.
4. 라이트가 기본이고, 헤더의 픽셀 스위치(`role="switch"`)로 밤 모드를 켠다. 고른 테마는 이 브라우저의 `localStorage`(`pokeailday.theme`)에 남고, 첫 그리기 전에 적용돼 낮 화면이 깜빡이지 않는다. 시스템 다크 설정은 따르지 않는다.
5. 밤 모드는 남색 하늘과 픽셀 별, 어두운 풀밭 필드다. 게임 창(대화창·지원 표·DS 화면)은 밤에도 밝은 창으로 남는다.
6. 섹션 구성: "AI로 작업하기 → 경험치 쌓기 → 포켓몬 레벨업" 띠를 소개 칸 안 경로 표시로 옮기고, 소개 세 항목은 세 열, 가이드 세 단계는 가로 세 칸, 업데이트 소식과 FAQ는 넓은 화면에서 나란히 둔다. 섹션 문구·아이템 줄·지원 표·포켓몬 고르기는 유지한다.
8. 2026-12-07 사용자 피드백("너무 밋밋해", "폰트들 너무 얇아서 가독성이 안좋아", "포켓몬 조우 백그라운드를 활용해. 그대로 따라하지말고"): 첫 화면·다운로드 띠·DS 필드에 조우 화면 구도의 하늘/풀밭 색띠와 새로 그린 풀 받침 SVG를 깐다. 밤에는 남색 띠와 청록 받침. 본문 굵기는 다음 피드백("폰트 너무 굵게했어")으로 regular(400)에 본문색·17px로 되돌리고, Bold는 제목·버튼·메뉴에만 쓴다.
9. 2026-12-07 "사람이 쓴거처럼 윤문", "이미지를 만들어서 붙이는 형식도 괜찮으니 모든 영역 훑고", "춤춘다는 표현보다는 뛰어다닌다": 한국어 문구를 humanize-korean으로 윤문(변경률 0.4%)하고 바닥글까지 해요체로 맞춘다. 펫 표현은 한국어 "뛰어다녀요", 영어 "runs around". 소개 경로와 가이드 세 단계 위에 조우 색띠 그림 장면(`scenes.tsx`)을 둔다.
10. 모바일(1000px 이하): 색띠를 아래쪽 고정 높이로 붙여 제목·본문을 가로지르지 않게 하고, 420px 이하 섹션 메뉴는 줄바꿈, 글 안 링크 터치 높이는 44px.
11. 없는 주소는 한국어·영어를 한 화면에 담은 404 페이지(잠만보가 길을 막고 자는 장면, 홈 링크, `noindex`)를 보여 준다.
12. Windows 칸은 GitHub 릴리스의 `.exe`·`.msi`·`.zip` 주소(`releaseWindowsUrl` 또는 `POKEAILDAY_WINDOWS_URL`)가 있을 때만 받기 링크가 된다. 그 클릭은 `download_clicked`에 `platform=windows`를 더한다. macOS 클릭 이벤트는 그대로다.
7. 지원 표는 현재 경험치 규칙([진행 규칙](../domain/progression.md))에 맞춰 세 줄이다: Claude Code·Codex(오름), Claude Desktop·Codex Desktop(작업 기록이 남는 Code·Work 세션과 Codex Desktop 채팅은 오름), ChatGPT·Claude 채팅(오르지 않지만 앱을 앞에 두고 쓰는 시간만큼 야생 포켓몬이 가까워짐). FAQ 토큰 답변도 같은 규칙으로 고친다.

Non-goals:
- Windows 설치 파일, 운영체제 자동 감지, 시스템 테마 따라가기.
- 게임 이미지 옮기기. 스프라이트는 기존 파일을 정수 배율로 쓰고, 받침 SVG와 그림 장면은 새로 그린다.

## Constraints and open decisions

- 크림 바탕·3px 오프셋 그림자는 기존 디자인 시스템이라 유지한다(디자인 검사기는 크림 바탕을 지적하지만 의도된 선택).
- 헤더 다운로드가 직접 받기에서 받기 칸 이동으로 바뀌어 `header` 클릭 지표가 사라지고 `hero`가 생긴다.

## Evidence and completion

- Targeted checks and acceptance evidence: `make web-build` 통과. 한국어·영어 데스크톱(1440)·모바일(375) 라이트·밤 스크린샷 확인, 모바일 가로 넘침 없음(scrollWidth 375). 디자인 검사기(크림 바탕 지적은 의도된 선택)와 마감 검토를 돌렸고, 검토가 짚은 여섯 가지(첫 화면 받기 버튼 높이, 라이트 포커스 테두리 대비, 글자 위 별, Windows 칸의 불필요한 비활성 표시, 밤 첫 그리기의 스위치 위치, 모바일 헤더 세 줄)를 고쳤다.
- Verification scope/date and skipped checks: 2026-12-07 로컬 정적 빌드와 운영 배포(`make web-deploy`, aab4f6fd). 배포 뒤 `pokeailday.com/`·`/en/`·`pokeailday.vercel.app/`이 새 화면을, 없는 주소가 404와 잠만보 페이지를 내는 것을 확인했다. 실기 휴대폰·Safari·Firefox 확인은 하지 않았다.
- Current contracts/tests/ADR/QA updated: [웹 제품 계약](../../apps/web/PRODUCT.md), [웹 디자인](../../apps/web/DESIGN.md).
- 이브이·잠만보 누락: 파일은 정상이었고, 로컬 확인용 `python3 -m http.server`의 연결 대기열(5)이 넘쳐 마지막 이미지 요청이 끊긴 것이었다. 배포 환경과 무관하며 확인용 서버를 대기열 128로 바꿨다.
- 모바일 재점검(320·375·768·1024px, 한국어·영어, 라이트·밤): 가로 넘침 없음, 화면 밖 메뉴 없음, 44px 미만 터치 대상은 로고 링크(32px)뿐. Windows 칸은 올바른 주소·잘못된 주소·주소 없음 세 빌드로 확인했다. 404는 `out/404.html`로 나오고 라이트·밤·모바일을 확인했다.
- 2026-12-24 갱신(사용자 요청): Windows 칸을 시험판 받기로 열고 설치 방법·ARM64 링크를 더했다. 현재 계약은 `apps/web/PRODUCT.md`에 있다.
- Unresolved follow-ups(위 갱신으로 처리): Windows 버전이 나오면 `releaseWindowsUrl`을 채우고 "준비 중" 문구(`description`, `windowsNote`, `platformNote`)를 고친다. 알림 띠(12월 4~5일 설치 파일)는 v0.1.0 사용자가 남아 있어 유지하며, 내릴 때 `siteNotice`를 null로 바꾼다.
