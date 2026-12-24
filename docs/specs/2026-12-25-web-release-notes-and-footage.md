# Change spec: 웹 업데이트 소식 페이지와 실제 게임 화면 영상

Status: Implemented
Owner: 사용자
Approval: 2026-12-25 사용자 요청("새 릴리즈 페이지 만들어서 뭐가 바뀌었는 지 리스트 페이지", "실제 인게임을 보여줄 수 있게") 뒤 "화면 밖 렌더로 영상" 선택, "인기 포켓몬들로 구성", "이로치로 하지말고".
Current contract: [웹 제품 계약](../../apps/web/PRODUCT.md), [웹 디자인](../../apps/web/DESIGN.md)
Related plan: 없음

## Change and acceptance

1. `/updates/`와 `/en/updates/`가 모든 버전의 바뀐 점을 최신순 목록으로 보여 준다. 0.4·0.3처럼 묶고, 묶음마다 그 시기에 들어온 화면의 영상을 둔다. 내용은 `updates.json`이 유일한 원본이다. 초기 14개 버전에 반복된 설치 안내 문장은 페이지 끝에 한 번만 쓴다.
2. 첫 페이지에 게임 화면 섹션을 두고 업데이트 소식은 최근 3개와 새 페이지 링크만 보인다.
3. 영상은 앱의 화면과 타임라인 코드가 그린다: 배틀(피카츄·갸라도스), 야생 만남(피카츄·잠만보), 진화(이브이·블래키), 체육관(유빈의 팬텀·리자몽), 알 부화(토게피). 색이 다른 포켓몬은 쓰지 않는다.
4. 영상은 보일 때만 내려받고 재생한다. 멈추기 버튼이 있고, 움직임 줄이기에서는 누르기 전까지 정지 화면이다.
5. Mac에서는 헤더 다운로드와 업데이트 소식의 받기 버튼이 설치 파일을 바로 받고, 다른 기기에서는 다운로드 칸으로 간다. 칩을 알려 주는 브라우저에서는 macOS 칸에 칩 이름을 붙인다. 설치 파일은 하나다. 화면 문구에서 "DMG"를 "앱"·"설치 파일"로 바꾼다(2026-12-25 추가 요청).
6. 소개 장면 아래 이름표와 첫 화면 미리보기의 "실제 앱 화면은 아니에요" 문구를 없앤다.

## Constraints and open decisions

- 영상은 게임 그림이라 `public/sprites/`(Git 제외)에 두고 `private-assets`에서 복원한다. 다시 만들면 `private-assets`에도 넣는다.
- 영상의 배틀 상황(레벨, HP 변화)은 장면을 보여 주려고 정한 값이다. 화면, 기술 연출, 문구는 앱 코드 그대로다.

## Evidence and completion

- Targeted checks and acceptance evidence: `WebFootageTests` 통과(영상 10편). `make web-build`, `make layout-check` 통과. 정적 빌드를 헤드리스 Chrome으로 열어 1440px·320px 한국어·영어에서 가로 넘침 없음, 보일 때 재생, 버튼으로 멈춘 뒤 스크롤해도 유지, 움직임 줄이기에서 정지 시작을 확인했다.
- Verification scope/date and skipped checks: 2026-12-25 로컬 정적 빌드. 실제 iPhone Safari는 확인하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `apps/web/PRODUCT.md`, `apps/web/DESIGN.md`
- Unresolved follow-ups and their active destination: 없음
