# Change spec: 웹 업데이트 소식과 알림 배너

Status: Implemented
Owner: char-yb
Approval: 2026-12-07 사용자 요청. 12-04~05 다운로드 버튼이 v0.1.0을 내려준 사고 뒤 "웹 페이지에 이렇게 소식을 전해줄 수 있는 공지사항 상단 탭"을 물었고, 업데이트 소식 칸과 일시 배너 제안에 "배너까지 하고 모든 반영사항에 대한 캡처 화면까지 보여줘"라고 답했다.
Current contract: [웹 제품 계약](../../apps/web/PRODUCT.md)

## Change and acceptance

1. 헤더 메뉴가 서비스 소개 · 사용 가이드 · **업데이트 소식** · FAQ가 된다. 업데이트 소식은 같은 페이지의 `#updates` 칸으로 간다(다른 메뉴처럼 한 페이지 안 이동).
2. 업데이트 소식 칸은 버전·날짜·바뀐 점을 최신순으로 보여 준다. 최근 3개는 펼쳐 두고, 나머지는 "이전 소식"을 눌러 연다.
   - 내용은 버전마다 이미 쓰는 앱 업데이트 안내(`latest.json`의 `notes` 한·영)다. `apps/web/src/app/updates.json`에 모아 두고, 날짜는 그 버전의 `latest.json`이 처음 커밋된 날(KST)이다. 업데이트 창의 안심 문장("업데이트해도 지금까지의 모험은 그대로 이어져요.")은 목록에서 뺀다.
   - 릴리스 때 `latest.json`과 같은 커밋에서 `updates.json` 맨 앞에 새 버전을 넣는다. 맨 앞 버전이 `latest.json`과 다르면 웹 빌드가 실패한다.
3. 알림 배너: `messages.ts`의 `siteNotice`가 있으면 헤더 위에 한 줄 배너를 띄운다. 없으면(`null`) 아무것도 그리지 않는다. 배너는 링크 하나를 가질 수 있다.
   - 첫 알림: 12월 4~5일에 받은 설치 파일이 첫 버전이라 스스로 업데이트되지 않으니 다시 받으라는 안내와 다운로드 칸 링크.

Non-goals:
- 공지 게시판, 글별 페이지, 배너 닫기 버튼, 기간 자동 종료. 배너는 문구를 지우고 다시 배포해 내린다.
- 앱 안 소식 창구 변경.

2026-12-08 [웹 알림 배너 닫기 변경](../archive/specs/2026-12-08-web-notice-dismissal.md)으로 방문자 닫기 버튼이 추가되었다.

## Constraints and open decisions

- 정적 빌드라 배너 표시·종료는 배포 시점에 정해진다.
- 11-19·11-24 짧은 구간에도 같은 로컬 설정으로 배포됐지만 그때 페이지 링크는 열어 보지 않아, 배너는 확인된 12월 4~5일만 적는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `make web-build` 통과, `updates.json` 맨 앞 버전을 바꾸면 빌드 실패. 한국어·영어 데스크톱(1440)·모바일(375) 스크린샷으로 배너·메뉴·업데이트 소식 칸(접힘·펼침)을 확인.
- Verification scope/date and skipped checks: 2026-12-07 로컬 정적 빌드. 배포는 하지 않았다.
- Current contracts/tests/ADR/QA updated: [웹 제품 계약](../../apps/web/PRODUCT.md), [앱 업데이트 릴리스 순서](../operations/app-updates.md).
- Unresolved follow-ups: 없음.
