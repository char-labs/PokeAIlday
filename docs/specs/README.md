# 진행 중 변경과 적용 범위 검토

[현재 계약의 주제별 경로](../README.md)를 먼저 사용한다. 아래는 진행·승인·검토 기록이지 전부 읽어야 하는 목록이 아니다. 날짜나 Approved만으로 구현 완료를 추정하지 않는다. 기존 동작 복원은 현재 계약과 테스트를 재사용한다.

완료·대체 기록 50개는 [이력](../archive/specs/README.md)으로 분리했다. 부분 대체와 상태 미통일 기록은 고유한 요구·호환 범위를 잃지 않도록 아래 검토 목록에 남겼다. 정책 충돌은 승인 근거를 확인하며, 명세가 필요하면 [짧은 변경 템플릿](../spec-template.md)을 사용한다.

## 명시된 승인·설계·검토 상태

- [첫 화면·포획·관동 진행 분모](2027-01-01-analytics-denominators.md)와 [사용자 흐름과 반복 사용 분석](2027-01-01-product-metrics-followup.md) — 두 앱 구현과 기존 데이터 검산 완료, 신규 버전 수신 검증 남음

- [GitHub 프로필 펫 전용 브랜치](2027-01-01-github-pet-branch.md) — macOS·Windows 기존 연결 자동 전환, 실제 계정 확인 남음

- [웹 첫 방문과 모험 카드](2026-12-29-discovery-and-adventure-card.md) — Implemented (로컬 웹과 Debug 앱 확인, 웹 배포와 운영 수신 미확인)

- [루기아·칠색조·세레비·뮤·뮤츠 출현 조건 조정](2026-12-28-legendary-encounter-conditions.md) — Implemented (2026-12-28 테스트, 실제 앱 확인 남음) — 루기아·칠색조·세레비는 성도 배지 8개, 뮤는 관동 배지 8개와 중앙값 50에서 Lv.50으로, 뮤츠는 기존 조건에서 Lv.70으로 나온다.
- [Antigravity·Gemini CLI·Copilot CLI·OpenCode·Cursor 작업 추적](2026-12-28-more-agent-usage-sources.md) — Implemented (2026-12-28) — 다섯 도구의 로컬 기록으로 춤추고 적립한다(macOS·Windows). Cursor는 응답 길이로 추정한다. 다섯 도구를 실제 프로그램으로, Windows 감지 지연 수정을 VM에서 확인했고, Cursor 승인 대기·Antigravity IDE 실물 확인이 남았다.
- [웹 업데이트 소식 페이지와 실제 게임 화면 영상](2026-12-25-web-release-notes-and-footage.md) — Implemented (2026-12-25) — `/updates/`에 버전별 바뀐 점을 모으고 앱이 그린 게임 영상을 보여 준다.
- [웹 사용 가이드 페이지](2026-12-25-web-guide-page.md) — Implemented (2026-12-25) — `/guide/`에서 설치부터 스타팅 가방, 배틀, 가방, 라운지까지 실제 앱 영상으로 알려 준다.
- [GitHub 프로필 펫의 사용과 이탈 분석](2026-12-23-github-pet-analytics.md) — Implementing (2026-12-23 테스트, 실제 GitHub 연결·운영 Mixpanel 수신 확인 남음) — 연결, 게시, 제거, 해제 이벤트와 `githubPetStatus` 속성으로 사용자 수와 이탈 지점을 본다.
- [Windows에서 GitHub 프로필에 대표 펫 올리기](2026-12-23-windows-github-profile-pet.md) — Implementing (2026-12-23 테스트·링크, 실제 GitHub 계정과 Windows 실기 확인 남음) — macOS와 같은 README 펫을 Windows 앱에서 올리고, 토큰은 DPAPI로 암호화한다.
- [GitHub 프로필 README에 대표 펫 GIF 올리기](2026-12-21-github-readme-pet-gif.md) — Implementing (2026-12-21 테스트, 실제 GitHub 계정 확인 남음) — 기기 코드로 한 번 연결하면 첫 파티 슬롯의 걷기·점프·춤 GIF와 레벨을 프로필 README에 자동으로 반영한다.
- [첫날 활동 안내 알림과 리텐션 진단 계측](2026-12-21-first-activity-guide-and-quit-analytics.md) — Implemented (2026-12-21 테스트, 실제 앱 알림·종료 이벤트 전송 확인 남음) — 스타터 뒤 활동 성장이 없으면 30분·24시간 뒤 알림, `app_quit` 종료 이유, `startup_result`의 Claude Code·Codex 기록 폴더 유무.
- [설정에서 데이터 초기화](2026-12-21-local-data-reset.md) — Implementing (2026-12-21 테스트 통과, 실제 앱 확인 남음) — 두 번 물은 뒤 세이브 한 부를 남기고 세이브·앱 설정을 지워 새 모험으로 다시 시작한다.
- [성도 희귀·초희귀는 관동 배지 8개 뒤 성도 배지로 열기](2026-12-20-johto-rare-by-johto-badges.md) — Implemented (2026-12-20 테스트, 실제 앱 확인 남음) — 성도 일반·준희귀는 관동 배지, 성도 희귀·초희귀는 관동 8개 뒤 성도 배지 수로 연다.
- [통신 화면 밖에서 받는 근처 신청](2026-12-18-nearby-invitations.md) — Implemented (두 Mac 알림·장시간 전력 확인 남음)
- [게임 패널을 정수 픽셀 배율로 그리기](2026-12-19-pixel-perfect-panel-scale.md) — Implementing (2026-12-19 테스트·실제 앱 패널과 펫, 펫 페이지 미리보기 확인 남음) — 원작 1픽셀을 화면의 정수 픽셀로만 그리고, 펫 그림과 펫 페이지 미리보기도 화면 픽셀에 맞춘다.
- [새 버전이 나오면 macOS 알림으로 알려 주기](2026-12-18-update-available-notification.md) — Implementing (2026-12-18 테스트·Debug 빌드, 실제 앱 확인 남음) — 켜져 있는 동안 6시간마다 업데이트를 확인하고, 새 빌드마다 한 번 로컬 알림을 보내 누르면 업데이트 안내를 연다. 서버 푸시는 하지 않는다.
- [펫 크기·스위치 값과 그에 따른 리텐션 분석](2026-12-17-pet-settings-analytics.md) — Implemented (2026-12-17 테스트·로컬 캡처, 운영 Mixpanel 수신 확인 남음) — 모든 이벤트와 사용자 프로필에 펫 크기(%)·고정·미니·이름·경험치 표시를 붙여 설정 분포와 설정별 리텐션을 나눠 본다.
- [펫 메뉴(우클릭)를 찾기 쉽게](2026-12-17-pet-menu-discoverability.md) — Implementing (2026-12-17 재설계, 실제 앱 확인 남음) — `pet_menu_used` 측정, 라운지 의자의 우클릭 안내 손님, 메뉴 「펫」 칸의 새로 딱지, 미리보기와 스위치가 있는 펫 페이지, 켠 값 공통 스위치·선택 버튼, 메뉴 막대 아이콘.
- [2세대(성도) 포켓몬 확장](2026-12-17-johto-generation.md) — Approved (2026-12-17, 1~6단계 완료, 7단계 배포 준비 2026-12-19) — 전국도감 #001–251로 넓히기 위한 출현·스타팅·진화·성도 체육관·보스 정책. 7단계에서 모든 빌드에 켰고 0.4.0 공개 전이다.
- [스타팅 가방 개편](2026-12-18-starter-briefcase-redesign.md) — Approved (2026-12-18, 구현 전) — 관동·성도 두 가방에서 6마리 중 고르는 픽셀 감성 3D 장면과 레드 보상 장면, 디자인 시스템 예외.
- [성도 관장·사천왕·목호·실버 대사](2026-12-17-johto-dialogue.md) — Approved (2026-12-17, 구현 전) — 원작 대사의 순서와 내용을 옮긴 한국어 대본과 앱에 맞게 바꾼 곳.
- [돈 단위를 한국어는 "원", 영어는 "$"로 맞추기](2026-12-16-money-unit.md) — Implemented (2026-12-16 테스트, 실제 앱 확인 남음) — 상점 등에 남은 "¥"·"엔"을 "원"으로, 영어의 "¥"를 "$"로 바꿔 화면마다 같은 단위를 쓴다.
- [병렬 작업의 토큰 적립을 분당 6,000 넘는 부분부터 절반으로](2026-12-16-parallel-token-damping.md) — Implemented (2026-12-16 테스트, 실기 남음) — Claude·Codex를 합친 적립에서 1분마다 6,000개를 넘는 부분은 절반만 세어, 서브에이전트를 많이 띄운 병렬 작업의 성장이 흐름 수에 비례하지 않게 했다.
- [업데이트 중에는 "나중에"를 숨기고, 오래 걸리면 다시 보이기](2026-12-15-update-later-after-stall.md) — Implemented (2026-12-16 테스트, 실제 업데이트 화면 확인 남음) — 내려받기·검증·설치 파일 준비 중에는 **나중에**를 숨기고 기다림 문구를 보인다. 같은 단계가 60초를 넘기면 다시 보여 누르면 업데이트를 취소한다.
- [데스크톱 펫 가로 중심을 몸 무게중심에 맞추기](2026-12-15-pet-horizontal-centring.md) — Verified (2026-12-15 macOS 테스트·Debug 앱, Windows 테스트·ARM VM) — 잘린 프레임 가운데 대신 보이는 픽셀의 x 평균을 창 가운데에 두어, 꼬리가 긴 포켓몬도 몸통이 이름·경험치 막대 위에 온다.
- [배지가 늘수록 진화형을 더 자주, 최근 나온 1단계는 잠시 쉬게](2026-12-15-wild-first-stage-variety.md) — Implemented (2026-12-15 테스트·분포 측정·Debug 앱 조우 확인, 4와 트레이너 배틀 제외 실기 남음) — 진화 비율 80% + 배지당 2%p, 직전 야생 5번에 나온 일반·준희귀 1단계는 다시 뽑고, 희귀 등급을 1%p 올렸다.
- [Claude·Codex 적립을 캐시 설정과 무관하게 맞추고 로컬 성장 1.8배·조우 기준 30,000으로](2026-12-15-codex-input-weight.md) — Implemented (2026-12-15 테스트·Debug 앱 실기) — 입력이 캐시 설정에 따라 다른 필드로 가서 같은 작업에 Codex가 약 2배 적립했다. Claude는 출력만, Codex는 출력 + 프롬프트 증가분의 1/3을 센다. 로컬 토큰 경험치는 1.8배, 조우 기준은 30,000으로 낮췄다.
- [창 가장자리에서 포물선으로 점프해 내려가기](2026-12-14-window-edge-leap.md) — Implemented (2026-12-14 테스트·macOS 14 실기) — AI 작업 중 창 가장자리를 넘을 때 일반·미니 펫 모두 60°로 점프해 포물선을 그리며 내려간다.
- [macOS 14 교환·대전 로비의 방화벽 안내](2026-12-14-sonoma-link-lobby-guide.md) — Implemented (2026-12-14 테스트·macOS 14 실기) — macOS 14에서 상대가 없으면 같은 Wi‑Fi와 방화벽 허용을 안내하고 네트워크 설정을 연다. 모서리 대각선 커서도 macOS 14에서 보인다.
- [게임 패널 크기를 브라우저처럼 조절](2026-12-14-browser-like-panel-resize.md) — Implemented (2026-12-14 테스트·실기) — ⌘+/⌘−/⌘0은 패널 확대·축소·기본 크기, 가장자리 끌기는 비율 유지, 펫 크기는 우클릭 메뉴.
- [세로 모니터에서 게임 패널을 더 작게](2026-12-14-portrait-panel-minimum.md) — Implemented (2026-12-14 테스트, 세로 모니터 실기 남음) — 패널 최소 높이를 사용 가능한 영역의 짧은 변의 20%로 정한다.
- [예약 실행·다른 세션 메시지로 시작한 Claude 턴의 펫 활동](2026-12-13-scheduled-turn-activity.md) — Implemented (2026-12-13 테스트·실제 기록 리더 확인, 설치판 실기 남음) — `/loop`·예약 깨우기나 다른 세션이 보낸 메시지로 시작한 턴도 알림 턴처럼 춤추고 적립한다.
- [웹 미리보기에서 펫 우클릭 메뉴 알려 주기](2026-12-12-web-pet-menu-preview.md) — Implemented (2026-12-12 로컬 빌드·Playwright, 배포) — 첫 화면 DS의 펫을 우클릭하거나 힌트 버튼을 누르면 앱과 같은 펫 메뉴가 열리고, 고른 항목이 하는 일을 대화창에 보인다.
- [관장전 포기는 회복하지 않기](2026-12-09-gym-forfeit-keeps-damage.md) — Verified (2026-12-09 테스트·실제 앱) — 포기는 소지금 손실과 암전만 받고 HP·PP·상태 이상은 그대로 둔다.
- [배지 화면의 보스 페이지](2026-12-09-boss-page.md) — Implemented (화면 테스트·실제 앱 확인, 레드 잠김·완주 실기 남음) — 배지 화면에 ▶ 페이지를 두고 그린·레드를 실루엣/모습과 대표 포켓몬으로 보인다.
- [관장 배지 획득 분석](2026-12-09-gym-badge-analytics.md) — 구현 완료, 운영 수집 확인 남음 — 배지별 첫 획득과 기존 배지를 `gym_badge_earned`로 보고한다.
- [비주기 첫 관장전의 기술을 직접 정하기](2026-12-09-giovanni-gym-moves.md) — Verified (2026-12-09 테스트·배포본 확인) — 비주기 파티가 고스트 타입을 견제할 기술을 쓴다.
- [요약의 능력 페이지를 마우스로 열기](2026-12-08-summary-stats-by-mouse.md) — Verified (2026-12-08 화면 테스트, 2026-12-09 배포본 확인) — 파티 칸에서 보고 있는 포켓몬을 한 번 더 누르면 능력 페이지로 바뀐다.
- [웹 페이지 DS 두 화면 재구성과 밤 모드](2026-12-07-web-redesign-ds-night.md) — Implemented; 2026-12-07 배포 — 첫 화면을 DS 두 화면으로, macOS 받기와 Windows 준비 중 칸, 라이트 기본·밤 모드 스위치, 지원 표를 현재 경험치 규칙 세 줄로.
- [웹 업데이트 소식과 알림 배너](2026-12-07-web-update-news-and-notice.md) — Implemented; 2026-12-07 배포 — 헤더에 업데이트 소식 메뉴와 `#updates` 칸(버전별 `latest.json` 안내, 최근 3개 + 이전 소식), `siteNotice`가 있을 때만 헤더 위 한 줄 배너.
- [조우 간격을 진행률에 넣기](2026-12-07-encounter-cooldown-in-progress.md) — Verified (2026-12-08 실제 앱 확인) — 대기 화면 진행률이 쌓인 진행과 조우 종료 뒤 180초 경과 중 느린 쪽이고, 100%가 되면 바로 조우가 생긴다.
- [웹·클라우드 작업은 세지 않는다고 안내](2026-12-07-cloud-usage-share.md) — Implemented — Claude·Codex의 웹·클라우드 작업은 이 Mac에 기록이 없어 세지 않는다고 앱 첫 안내와 웹 FAQ에 적는다. 계정 사용률(%)은 채팅과 섞여 쓰지 않기로 했다.
- [그린·레드 클리어 분석](2026-12-07-boss-clear-analytics.md) — 구현 완료, 운영 수집 확인 남음 — 보스별 첫 승리와 기존 클리어 보고를 기존 가명 세이브 ID로 집계한다.
- [볼트태클 피카츄 이스터에그](2026-12-07-wild-pikachu-volt-tackle.md) — Verified (2026-12-08 실제 앱 배틀·포획 확인) — Lv.20 이상 야생 피카츄가 1/100 확률로 기술 한 칸을 볼트태클로 바꿔 나온다. 반동·연출은 기존 원작 규칙·스크립트 그대로, 교환 합법성에 예외 추가.
- [Windows 앱 1차 — 데스크톱 펫과 토큰 성장](2026-12-06-windows-app.md) — Implementing — Rust + Win32로 투명 펫 창·트레이·Claude/Codex 토큰 성장만 만든다. 메모리·CPU·배터리 효율이 최우선(대기 20 MB·CPU 0.1% 미만, 이벤트 기반 파일 감시, 숨김·화면 꺼짐 시 깨움 0회). Rust·DPAPI·대기/춤·네이티브 스타터 대화상자로 확정.
- [Windows 앱 — macOS 앱 UI 전부 옮기기](2026-12-12-windows-macos-ui-parity.md) — Approved — 1차 non-goal인 게임 화면 전체를 macOS와 같은 모양·동작으로 옮긴다. 우클릭 메뉴는 Windows 메뉴에 macOS 항목, 단축키는 Ctrl. 소프트웨어 캔버스·Rust 규칙 이식·걷기/둥실 효과는 절전 시 정지(P1~P5 승인).
- [Windows 앱 — 설정 화면 다섯 행](2026-12-13-windows-settings.md) — Approved — 알림(트레이 풍선)·언어·배틀 대기 화면(기존 화면 이식)·라운지 켜기·끄기·업데이트 확인(누를 때만 `latest.json`의 `windows` 항목을 읽음)을 Windows에서 동작하게 한다.
- [Windows 앱 — 근처 교환과 통신 대전](2026-12-14-windows-trade-and-link-battle.md) — Approved — macOS와 같은 Bonjour 프로토콜로 Windows↔Windows·Windows↔Mac 교환과 통신 대전을 연다. 대전은 전투 엔진을 macOS와 바이트 단위로 맞춘다.
- [크래시 진단 분석](2026-12-04-crash-diagnostics.md) — Implemented (2026-12-29 격리 Release의 Mixpanel QA 수신 확인) — MetricKit 크래시 진단을 받으면 `app_crashed`에 버전·예외 번호·앱 프레임 오프셋(최대 8개)·실행 파일 UUID만 보낸다. 줄 번호는 릴리스 dSYM으로 푼다.
- [조우 게이지에서 만나는 일반 트레이너전](2026-12-04-local-trainer-battles.md) — Implementing — 야생 세 번 뒤 네 번째 조우는 HGSS 일반 트레이너 14직업(엘리트트레이너 포함) 중 하나. 원작 파티 구성(최대 5마리, 4~5마리는 드묾)·상금 계수, 파티에 맞춘 레벨, 경험치 야생과 같은 1.25배, 도망 불가 문구, 회복 없음.
- [배틀 파티 화면의 HP 회복 연출](2026-12-04-battle-party-hp-restore.md) — Implemented; 실제 앱 확인 완료 — 배틀 중 회복 도구는 배틀 파티 화면에서 원작 결과 문구와 함께 카드 HP가 한 프레임에 1씩 오르고, 입력 뒤 쓰고 배틀로 돌아간다.
- [선택 업데이트 "나중에"를 빌드마다 한 번만](2026-12-04-update-later-once-per-build.md) — Implementing — 나중에 누른 빌드는 재실행해도 다시 띄우지 않고, 더 새 빌드에서 한 번 다시 보인다.
- [실행 중인 Claude·Codex의 기록 폴더를 찾아 추적한다](2026-12-02-agent-home-discovery.md) — Implemented; 실제 앱 확인(실제 alias·Orca Codex·재시작 뒤 기억한 폴더) 완료 — alias·Orca 계정/프로필·cmux 프로필로 바꾼 `CODEX_HOME`·`CLAUDE_CONFIG_DIR`을 실행 중인 프로세스에서 찾아 읽고, hardlink 미러를 한 번만 센다.
- [게임 대화창 공통화](2026-12-01-dialogue-system.md) — 시설·NPC·배틀과 전용 그림 창의 대사 배치.
- [라운지를 한 방으로](2026-12-01-lounge-one-room.md) — Implementing — 세 시설과 통신층을 통신방 벽·바닥의 한 방으로 합치고 창구를 벽에 붙인다. 통신 접수는 원작처럼 카운터 문과 안쪽 문으로 들어간다. 효과음 없음, 손님은 들어올 때마다 4명, 프런티어 접수원 제외.

- [라운지 조작·프런티어 PC·TV 뉴스](2026-12-01-lounge-interactions-and-news.md) — Implementing — `Space`로 말 걸기, 로비 PC, 로비 TV의 버전 뉴스(수치 없이).
- [라운지 길 안내](2026-12-01-lounge-wayfinding.md) — Implementing — 첫 입장 안내 한 번, 시설 카펫과 원작 지역 이름 창, 다음 버전 업데이트 안내 문안(상점·PC·통신이 라운지로, 단축키 번호 변경).
- [들판 대기 화면의 시간대 하늘](2026-12-03-field-time-of-day.md) — Implementing — Mac 시스템 시간대 기준으로 새벽(4–6)·낮·노을(17–20)·밤(20–4) 하늘과 땅 색, 경계 앞뒤 30분 동안 섞임.
- [이로치 미니 펫 아이콘](2026-12-03-shiny-mini-pet-icon.md) — Implementing — 이로치 대표의 미니 펫을 같은 하트골드 아이콘에 종별로 직접 정한 이로치 색을 칠해 그림.
- [이로치 출현·포획 분석](2026-12-03-shiny-analytics.md) — Implementing — 이로치 조우 저장 때 `shiny_encounter_available`, 포획 저장 때 `shiny_capture_completed`(도감 번호만).
- [라운지 첫 안내와 옆벽 창구 카펫](2026-12-06-lounge-intro-and-counter-mats.md) — Implementing — 첫 안내에 상점·BP 교환소·PC 위치와 NPC 꿀팁 두 쪽을 더하고 다시 한 번 보이며, BP·상점 점원 앞에 돌린 입구 매트를 깐다.
- [레벨에 따라 진화형이 나오는 야생 출현](2026-12-11-wild-evolved-encounters.md) — Verified (2026-12-11 테스트, 2026-12-12 배포본 세이브 확인) — 일반·준희귀 야생이 진화 기준 레벨을 넘으면 80%로 진화형(돌·교환은 Lv.40), 초희귀 진화형은 가장 낮은 일반 종 이하로 상한, 윈디·갸라도스는 초희귀 유지, 가디·잉어킹은 다시 뽑기.
- [쓰러진 뒤 상성을 보고 다음 포켓몬 내보내기](2026-12-12-trainer-replacement-after-faint.md) — Verified (2026-12-12 테스트, macOS 14 가상 머신 실제 앱) — 관장·트레이너가 쓰러진 뒤 약점이 가장 작고 효과가 굉장한 기술이 있는 포켓몬을 내보내 다음 턴 교대를 없앤다.
- [배틀 HP 표시 어긋남 분석](2026-12-16-battle-hp-display-mismatch-analytics.md) — Implementing — 맞는 페이지가 HUD가 보여 준 HP와 다른 값에서 시작하면 상대마다 한 번 `battle_hp_display_mismatch`(HP 숫자·화면 종류·배틀 종류만).
- [라운지 입장·시설 이용 분석](2026-12-11-lounge-usage-analytics.md) — Implementing — 메뉴에서 라운지를 열 때 `lounge_entered`, 시설에 말을 걸 때 `lounge_facility_used`(`facility`만).
- [라운지 켜기·끄기 설정](2026-12-03-lounge-setting.md) — Implementing — 라운지를 기본으로 켜고, 설정에서 끌 수 있게 하며, 첫 방문 안내에 그 사실을 한 번 알리고, 바꿀 때 `lounge_setting_changed`를 기록.
- [배틀 대기 화면을 들판으로 통일](2026-12-03-encounter-waiting-theme.md) — 설정의 테마 선택과 선택 이벤트를 종료하고 기존 설정에 관계없이 들판을 표시한다.
- [야생 출현 대기 화면의 풀숲과 파티](2026-12-02-wild-waiting-field-and-party.md) — Implementing — 대기 화면을 두 화면으로(위는 대표 펫이 선 루트 29 풀숲, 흔들림이 펫에게 다가옴; 아래는 원작 파티 화면). 조우는 원작 배틀 등장과 싸운다·가방·나중에·포켓몬 명령으로.
- [포획 뒤 이름 질문을 원작 배틀 화면으로](2026-12-02-capture-nickname-question.md) — Implementing — 검은 화면에서 페이드인, 배틀 배경 가운데의 포켓몬과 메시지 창, 아래화면 배틀 예/아니요, 예면 페이드아웃 뒤 이름 입력.
- [비전머신 기술과 스킬스웹을 배틀에서 쓰기](2026-12-02-hm-battle-moves.md) — Implementing — 풀베기·공중날기·파도타기·괴력·바위깨기·락클라임·스킬스웹을 배틀 규칙에 넣어, 호환되는 포켓몬이 기술머신 화면에서 배울 수 있다.
- [학습장치](2026-12-02-exp-share.md) — Implementing — 마티스 첫 승리(배지 3개 이상 세이브는 처음 열 때) 한 번 받는 지닌 도구. 경험치를 원작처럼 반씩 나누고, 놓아주기·교환에서 가방으로 돌아온다.
- [가방 도구 메뉴의 버린다와 이동](2026-12-02-bag-item-menu-trash-and-move.md) — Implementing — 원작 도구 메뉴의 「버린다」(수량·확인)와 「이동」(포켓 안 순서 저장).
- [픽업 중지](2026-12-01-turn-off-pickup.md) — Implementing — 픽업 특성이 배틀 뒤 도구를 줍지 않는다. 이미 지닌 도구는 그대로 둔다.
- [라운지 프렌들리숍 자판기](2026-12-01-lounge-vending-machine.md) — Implementing — 숍 음료 선반과 유리 냉장고가 원작 자판기처럼 한 개씩 팔고(1/64 덤), 사고 나면 메뉴로 돌아온다.
- [라운지 회복 기계 충전 표시](2026-12-03-lounge-heal-machine-charge.md) — Implementing — 간호사 대사 위의 막대·퍼센트 대신 회복 기계의 벽 화면이 충전에 따라 어두운 청록 → 청록 → 밝은 청록으로 켜진다. 트레이는 원작처럼 비고, PC 화면은 말을 걸 때만 켜진다.
- [라운지 간호순 회복 연출](2026-12-01-lounge-center-heal-animation.md) — Implementing — 원작 포켓몬센터처럼 볼을 건네고, 기계에 파티 수만큼 볼을 놓고, 볼과 화면이 깜빡인 뒤 돌려받고 인사한다. 소리 없음.
- [메뉴 배지 아이콘과 야생 출현 이름](2026-12-01-menu-badge-icon-and-wild-title.md) — Implementing — 메뉴 "배틀"을 "야생 출현"으로, 배지 아이콘은 마지막으로 얻은 배지, 그린·레드를 모두 이기면 왕관.
- [라운지 러닝슈즈와 손님 걸음 속도](2026-11-30-lounge-running-shoes.md) — Implementing — Space·Shift를 누른 채 걸으면 원작 대시(60Hz 8프레임, 달리기 그림)로 달린다. 손님 대기·걸음을 60Hz로 바꿔 원작 속도로 되돌린다.
- [라운지 프런티어 로비·프렌들리숍 보강](2026-11-30-lounge-frontier-mart-additions.md) — Implementing — 전광판 1세대 스타팅, 부스 뒷벽 어두운 판 제거, 로비 이동, 프런티어 접수원(준비 중 안내), 점원 아래쪽 대화, 음료 진열장 구매.
- [라운지의 안내 NPC](2026-11-30-lounge-guide-npcs.md) — 시설마다 2~3명의 원작 손님이 자기 일화로 팁을 들려준다. 원작처럼 시작 칸 주변 한 칸 안을 무작위로 걷는다.
- [라운지 1차](2026-11-30-lounge-v1.md) — Implementing — 메뉴의 통신·숍·PC를 라운지 한 칸으로 바꾸고, 프런티어·센터·숍 1층과 통신층을 걸어 다니며 직원·PC로 기존 화면을 연다. 센터 회복 게이지.
- [라운지 2차 — 배틀프런티어 로비 BP 교환](2026-11-30-lounge-frontier-bp.md) — In progress — 통신 대전 승리로 받은 BP를 배틀프런티어 로비 접수대 점원에게서 쓴다. 노력치·지닌도구.
- [라운지 3차 — 프런티어 로비의 포켓슬론 숍 부스](2026-11-30-lounge-pokeathlon-booths.md) — Implementing — 로비 문장 바닥 좌우에 포켓슬론 돔 숍 부스를 옮기고 BP 점원을 원작 부스 간격으로 세운다.
- [지니게 하다와 맡다](2026-11-30-give-and-take-held-items.md) — Approved — 파티 메뉴와 가방에서 도구를 지니게 하거나 맡는다. 배틀 뒤 도구 처리는 별도 변경이다.
- [배틀이 끝난 뒤의 지닌 도구](2026-11-30-held-items-after-battle.md) — Implementing — 탁쳐서떨구기로 떨어진 도구는 배틀 뒤 돌아오고, 야생·NPC 상대는 도구를 빼앗거나 바꾸지 못한다.
- [레벨 범위를 넘는 종은 야생 후보에서 뺀다](2026-11-29-wild-level-range-candidates.md) — Implemented — 종별 최소 레벨이 야생 레벨 범위 윗값보다 높은 종(전설·환상 포함)은 출현하지 않는다. 뮤 최소 레벨 70.
- [관장 도전 확인과 포기 패배 안내](2026-11-28-gym-challenge-confirmation.md) — Implemented; 실제 앱 확인 남음 — 도전·재대결 전 한 번 묻고, 포기는 소지금 일부 손실(금액 비공개)과 전원 회복을 알린 뒤 전멸 패배와 같은 패널티로 처리한다.
- [걷다가 점프하기와 화면 가장자리 잘림](2026-11-28-walking-hop-and-screen-edges.md) — Implemented — 걷는 펫이 8~20초마다 앞으로 나아가며 Dock 점프와 같은 포물선으로 뛴다. 춤추는 몸짓까지 화면 안에 들어오게 걷기 범위를 잡는다.
- [근처 Mac과 통신대전](2026-11-28-local-network-battle.md) — Implemented; 두 Mac 확인 남음 — 같은 Wi‑Fi의 Mac끼리 서버 없이 싱글배틀·플랫배틀과 3vs3·6vs6·자유로 대전하고, 상대별 승·패·무를 세이브에 남긴다.
- [하단 Dock 위 걷기](2026-11-27-bottom-dock-foothold.md) — Implemented — 하단 Dock 선반을 발판으로 쓰고 Dock 옆 바닥은 화면 맨 아래, Dock 끝과 옆면에서 점프로 오르내린다. 폭은 Dock 설정으로 추정.
- [낮은 창은 펫 발판에서 뺀다](2026-11-27-low-window-footholds.md) — Implemented — 높이 60pt 이하 창(보이지 않는 Chrome 띠 등)에는 착지하지 않는다.
- [조작된 포켓몬 교환 차단과 안내](2026-11-27-tampered-trade-notice.md) — Implemented — 보내기 전 자기 검사와 "조작된 포켓몬은 교환할 수 없어요" 안내, 받는 쪽 거절 이유 전달(`offerRefused`). 두 앱 실측 남음.
- [하트비늘과 기술 떠올리기](2026-11-26-heart-scale-move-relearner.md) — Approved — 원작 레벨업 기술표 기준 떠올리기(진화 전 단계 기술 포함, 결정 F), 하트비늘 원작 도구, 야생 승리 드롭 10%와 가방 사용.
- [야생 조우 게이지와 배틀 선택](2026-11-25-wild-encounter-prompt.md) — 활동 표본을 게이지에 반영하고 출현 시 예·아니요를 선택한다.

- [2026-11-24-pc-storage-drag-and-panel-size.md](2026-11-24-pc-storage-drag-and-panel-size.md) — Implemented — PC 드래그앤드롭·원작 놓아주기 순서·메시지창 위치, 실행 시 패널 크기 유지, 펫 크기 우클릭 메뉴·키보드 안내(PC 메뉴 안은 검토 후 철회).
- [2026-11-24-early-wild-level-easing.md](2026-11-24-early-wild-level-easing.md) — Implemented — 2026-11-24 사용자 요청: 파티·박스에 Lv.25 이상이 없으면 야생 출현 레벨 범위를 1 낮춘다.

- [사천왕 연속 도전과 그린·레드 재도전](2026-12-22-league-runs-and-boss-rematches.md) — Implemented; 실제 앱 확인 남음 — 지면 일목부터, 클리어 뒤 계속 도전, 그린은 일요일 밤, 레드는 목호 승리마다.
- [관장 재대결](2026-11-24-gym-leader-rematch.md) — Implemented — 2026-11-24 사용자 결정: 배지 8개 뒤 관장별 요일·낮/밤 두 타임 재대결, 원작 재대결 파티의 관동 도감 대체, 상금만 지급, 패배해도 소지금 유지.
- [그린·레드 숨김 도전](2026-11-24-green-red-hidden-challenge.md) — Implemented — 2026-11-24 사용자 결정: 배지 8개 전 숨김, 그린 → 레드 순서의 보스 도전 화면, "새 보스" 알림, 공개 릴리스 설명에는 보스 추가만 쓴다.
- [그린과 레드의 로컬 트레이너전](2026-11-24-green-red-trainer-battles.md) — 배지 8개 이후 보스 전투, HGSS 고정 파티와 기술. 순서·숨김은 위 명세가 대체.

- [마스터볼 보상과 포획](2026-11-24-master-ball-reward.md) — 여덟 번째 관장 선물과 기존 사용자 상점 안내.

- [2026-11-24-evolution-stone-items.md](2026-11-24-evolution-stone-items.md) — 진화의 돌 5종, 필드 가방 도구 포켓과 아이콘.
- [2026-11-24-evolution-stone-use.md](2026-11-24-evolution-stone-use.md) — 프렌들리숍 구매, 대상·결과 확인과 한 번에 저장되는 1세대 진화.

- [2026-11-23-recovery-item-use-confirmation.md](2026-11-23-recovery-item-use-confirmation.md) — Verified (2026-11-26 실제 앱 확인) — 2026-11-23 사용자 요청: 회복 도구 사용 전 예/아니요 확인.
- [2026-11-23-hgss-gym-leader-battle-start.md](2026-11-23-hgss-gym-leader-battle-start.md) — Implemented; 실제 앱 확인 남음 — 2026-11-23 사용자 결정: 관장전 시작을 원작 컷인·관장 등장·파티 게이지·상대 볼 순서로 재현.
- [2026-11-23-hgss-battle-intro-trainer-send-out.md](2026-11-23-hgss-battle-intro-trainer-send-out.md) — Implemented; 실제 앱 확인 남음 — 2026-11-23 사용자 결정: 배틀 시작에 주인공 뒷모습 입장과 볼 던지기를 원작 HGSS 순서·수치로 재현.
- [2026-11-23-hgss-korean-move-names.md](2026-11-23-hgss-korean-move-names.md) — Implemented — 2026-11-23 사용자 결정: 기술 한국어 이름 40개를 하트골드 한국판(4세대) 이름으로(앱·서버 카탈로그). 특성·도구는 근거 부족으로 유지.
- [2026-11-24-update-feed-fallback-host.md](2026-11-24-update-feed-fallback-host.md) — Implemented — 2026-11-24 사용자 결정: pokeailday.com이 막히면 앱이 vercel.app에서 업데이트를 확인하고, vercel.app 페이지 리디렉션을 없앤다. 기존 차단 사용자는 한 번 직접 설치.

- [2026-11-23-token-growth-windows.md](2026-11-23-token-growth-windows.md) — 분·시간 단위 토큰 성장과 실제 진화 완료 연결.

- [2026-11-23-daily-token-growth-analytics.md](2026-11-23-daily-token-growth-analytics.md) — KST 날짜·포켓몬별 유효 토큰 구간과 실제 XP 증가량.

- [2026-11-23-progression-analytics.md](2026-11-23-progression-analytics.md) — 스타터 선택률, 성장 속도, 야생 조우 기준 비교를 위한 macOS 이벤트.

- [2026-11-23-claude-background-command.md](2026-11-23-claude-background-command.md) — Implemented; 실제 앱 확인 남음 — 2026-11-23 사용자 결정: Claude 알림 턴을 작업으로 치고, 백그라운드 Bash가 살아 있는 동안 턴이 끝나도 펫 춤 유지.
- [2026-11-23-codex-background-command.md](2026-11-23-codex-background-command.md) — Implemented; 실제 앱 확인 남음 — 2026-11-23 사용자 결정: Codex 턴이 띄운 백그라운드 명령이 살아 있는 동안 상한 없이 펫 춤 유지(명령 단위 판정).
- [2026-11-23-dmg-install-experience.md](2026-11-23-dmg-install-experience.md) — DMG 드래그 안내 및 읽기 전용 사본에서 첫 실행 시 설치 안내.
- [2026-11-22-local-network-trade.md](2026-11-22-local-network-trade.md) — Implementing; 원작 교환 연출과 실제 두 Mac 확인 남음 — 같은 Wi‑Fi의 Mac끼리 트레이너 카드로 상대를 고르고 포켓몬을 한 마리씩 교환.
- [2026-11-21-trainer-card.md](2026-11-21-trainer-card.md) — Implemented; 실제 앱 조작 확인 남음 — 트레이너 이름·모습·ID와 원작 트레이너 카드(앞뒷면, 관동 배지 케이스), 첫 포켓몬 전 이름 정하기.
- [2026-11-20-battle-party-select-pokemon.md](2026-11-20-battle-party-select-pokemon.md) — 배틀 교체는 모든 칸을 고를 수 있고, 원작 고르기 화면에서 교체한다·능력치를 본다·기술을 본다를 고른다. 기절·출전 중이면 원작 안내를 띄운다.
- [2026-11-20-pp-item-move-selection.md](2026-11-20-pp-item-move-selection.md) — PP 도구는 원작처럼 필드에선 파티 메뉴 창, 배틀에선 배틀 파티 PP 화면에서 기술을 고르고, 두 곳 모두 남은/최대 PP를 보이고, 회복 시 PP가 1씩 오르며, 가득 찬 기술은 "사용해도 효과가 없다!"를 띄운다.
- [2026-11-20-desktop-pet-pixel-sharpness.md](2026-11-20-desktop-pet-pixel-sharpness.md) — 데스크톱 펫을 확대해도 스프라이트·이름·경험치 바를 정수 픽셀로 선명하게 그린다.
- [2026-11-20-knockout-turn-end-and-starting-money.md](2026-11-20-knockout-turn-end-and-starting-money.md) — 상대를 쓰러뜨린 턴은 경험치 → (상대가 남았을 때만) 턴 끝 처리, 시작 소지금 5,000원.
- [2026-11-20-wild-reward-and-settings-order.md](2026-11-20-wild-reward-and-settings-order.md) — 출현 레벨 중앙값 −2~+1, 저장·설정 업데이트 항목을 맨 아래로, 배틀 대기 화면의 출현 진행 미터, 게임 패널 크기 한도와 실행 시 초기화.
- [2026-11-20-battle-tap-and-shop-in-battle.md](2026-11-20-battle-tap-and-shop-in-battle.md) — 배틀 하단 화면 클릭으로 대사 넘기기, 배틀 중 상점 구매 안내, 메뉴 진입 시 화면 초기화.
- [2026-11-19-installed-app-update-recovery.md](2026-11-19-installed-app-update-recovery.md) — 설치된 앱으로 전환하고 설정에서 업데이트를 다시 확인한다.
- [2026-11-19-local-battle-return-to-menu.md](2026-11-19-local-battle-return-to-menu.md) — 로컬 배틀 결과 안내 뒤 메인 메뉴 복귀.
- [2026-11-19-harness-vault-and-ui-check.md](2026-11-19-harness-vault-and-ui-check.md) — Verified(실제 배포·ui-qa 실사용 미확인) — 2026-11-19 사용자 요청: Obsidian 하네스(Claude Code·Codex), 빠른 UI 검사, 릴리스 점검.
- [2026-11-18-launch-at-login.md](2026-11-18-launch-at-login.md) — Implemented; 릴리즈 빌드 실제 확인 남음 — 2026-11-18 사용자 결정: 스타터 선택 직후 묻지 않고 로그인 항목에 등록하고 이벤트 기록.
- [2026-11-18-hgss-residual-effect-animation.md](2026-11-18-hgss-residual-effect-animation.md) — Implemented; 실제 앱 조작 확인 남음 — 2026-11-18 사용자 요청: 씨뿌리기 등 턴 끝 효과의 애니메이션과 HP 변화를 원작대로.
- [2026-11-18-party-lead-is-first-slot.md](2026-11-18-party-lead-is-first-slot.md) — Implemented; 실제 앱 조작 확인 남음 — 2026-11-18 사용자 피드백(배틀 교체 뒤 대표가 바뀜)과 B안 선택: 파티 1번 칸이 대표.
- [2026-11-18-hgss-bag-machine-artwork.md](2026-11-18-hgss-bag-machine-artwork.md) — Verified(실제 앱 화면 미확인) — 2026-11-18 사용자 요청: 가방 포켓을 원작 아이콘만으로, TM/HM 디스크·번호 표시를 원작 그래픽으로.
- [2026-11-18-bag-pockets-and-recent-order.md](2026-11-18-bag-pockets-and-recent-order.md) — Verified(실제 앱 화면 미확인) — 2026-11-18 사용자 요청: 가방의 PP 포켓을 회복으로 합치고 최근 획득 순 정렬.
- [2026-11-18-local-opponent-strategy.md](2026-11-18-local-opponent-strategy.md) — Verified — 로컬 상대 전술과 관장 자발 교대. 고정 시드와 macOS 검증 범위.

- [2026-11-03-base-entity-and-id-relations-design.md](2026-11-03-base-entity-and-id-relations-design.md) — Implementing
- [2026-11-03-gym-badge-case-design.md](2026-11-03-gym-badge-case-design.md) — Approved
- [2026-11-03-server-ddd-event-storming-design.md](2026-11-03-server-ddd-event-storming-design.md) — Approved
- [2026-11-04-api-layer-separation.md](2026-11-04-api-layer-separation.md) — Approved by user request
- [2026-11-04-commit-time-persistence.md](2026-11-04-commit-time-persistence.md) — Approved by user request
- [2026-11-04-data-adapter-jooq.md](2026-11-04-data-adapter-jooq.md) — Approved by user request
- [2026-11-04-identity-jooq.md](2026-11-04-identity-jooq.md) — Approved by user request
- [2026-11-05-app-update-design.md](2026-11-05-app-update-design.md) — Approved — 2026-11-05 사용자가 필수/선택 정책 및 이 설계의 구현을 승인했다.
- [2026-11-05-encounter-progress-design.md](2026-11-05-encounter-progress-design.md) — Approved — 2026-11-05 사용자 요청에 따른 정책 변경.
- [2026-11-05-hgss-battle-reproduction.md](2026-11-05-hgss-battle-reproduction.md) — Approved — 사용자 2026-11-05 웹 조사 및 HGSS 배틀 디자인·애니메이션 재현 요청.
- [2026-11-05-multi-device-activity-design.md](2026-11-05-multi-device-activity-design.md) — Approved — 2026-11-05 사용자가 앞선 기술·UX 제안의 스펙 작성 및 구현을 승인했다. 별도 관리 UI를 늘리지 않는 추가 지시를 포함한다.
- [2026-11-05-token-growth-v3.md](2026-11-05-token-growth-v3.md) — Approved; supersedes 2026-11-04-token-growth-v2.md
- [2026-11-06-developer-web-redesign.md](2026-11-06-developer-web-redesign.md) — Implementing
- [2026-11-06-pvp-performance-improvements.md](2026-11-06-pvp-performance-improvements.md) — Draft — 사용자 검토용, 구현 승인 전
- [2026-11-07-all-move-completion.md](2026-11-07-all-move-completion.md) — Approved by the user's request to finish remaining move playback, Korean grammar and battle XP.
- [2026-11-07-summary-learning-layout.md](2026-11-07-summary-learning-layout.md) — approved user request; implemented and verified for the scoped layout/learning changes. Full original game parity remains open.
- [2026-11-08-party-icons-and-learning-confirmation.md](2026-11-08-party-icons-and-learning-confirmation.md) — Approved by the user's bug-fix request.
- [2026-11-08-revival-items.md](2026-11-08-revival-items.md) — Approved by the user's item-addition request.
- [2026-11-09-badge-case-simplification.md](2026-11-09-badge-case-simplification.md) — Approved direction — user requested replacing verbose badge rows with icons or another concise presentation and proceeding. This is a scoped presentation/copy refinement; challenge eligibility, progression, data and commands remain unchanged.
- [2026-11-09-client-server-responsibilities.md](2026-11-09-client-server-responsibilities.md) — Approved — 2026-11-09 사용자 결정. 역할과 캐주얼 온라인 신뢰 정책의 승인이다.
- [2026-11-09-hgss-frame-parity.md](2026-11-09-hgss-frame-parity.md) — Approved intent, implementation in progress. User explicitly requested full-frame original/app comparison and correction, continuing the existing original-animation spec.
- [2026-11-09-online-services-design.md](2026-11-09-online-services-design.md) — Draft — 책임 분담과 로컬 포켓몬 사용 정책만 승인됐다. 아래 프로토콜·데이터 모델·동기화 방식은 제안이다.
- [2026-11-09-product-value-metrics.md](2026-11-09-product-value-metrics.md) — Approved — 2026-11-09 사용자가 아래 지표 방향·우선순위를 후속 명세와 Obsidian에 기록하도록 승인했다.
- 로컬 저장 암호화 명세 (로컬 전용) — reviewing
- [2026-11-13-macos-localization.md](2026-11-13-macos-localization.md) — Implementing
- [2026-11-13-wild-encounter-token-threshold.md](2026-11-13-wild-encounter-token-threshold.md) — Verified
- [2026-11-13-pet-window-size-and-position.md](2026-11-13-pet-window-size-and-position.md) — Implementing
- [2026-11-13-desktop-pet-motion-variety.md](2026-11-13-desktop-pet-motion-variety.md) — Approved — 2026-11-13 사용자가 권장안(대기 12fps·작업 24fps, 작업 종료 시 등장 모션 1회)을 승인했다.
- [2026-11-13-app-version-notice.md](2026-11-13-app-version-notice.md) — Verified (0.1.7→0.1.8 실제 업데이트) — 2026-11-13 사용자 요청. 새 버전 확인은 웹 정적 `latest.json`으로 결정.
- [2026-11-15-party-reorder.md](2026-11-15-party-reorder.md) — Implemented; 실제 앱 조작 확인 남음 — 2026-11-15 사용자 요청. 대표 결정은 2026-11-18 1번 칸 대표 명세로 대체.
- [2026-11-15-sparkle-static-updates.md](2026-11-15-sparkle-static-updates.md) — Verified (build 9→10 앱 안 업데이트) — 2026-11-15 사용자 선택: Sparkle을 v0.1.7에 포함.
- [2026-11-15-web-seo.md](2026-11-15-web-seo.md) — Implemented; Search Console 등록 완료(사용자), Rich Results 확인 남음 — 2026-11-15 사용자 요청: 배포된 웹에 SEO 적용.
- [2026-11-15-summary-original-screens.md](2026-11-15-summary-original-screens.md) — Implemented; 실제 앱 확인 남음 — 2026-11-15 사용자 요청: 요약 화면 원작 재현, 배틀 기술 커서 기억, 실행 도중 턴 애니메이션.
- [2026-11-15-gym-victory-and-benched-exp.md](2026-11-15-gym-victory-and-benched-exp.md) — Implemented; 실제 조작 확인 남음 — 2026-11-15 사용자 버그 제보: 관장 승리 후 화면, 벤치 포켓몬 경험치 표시.
- [2026-11-16-pokemon-nickname.md](2026-11-16-pokemon-nickname.md) — Implemented; 실제 앱 확인 완료 — 2026-11-16 사용자 요청: 닉네임 변경, HGSS 이름 입력 키보드, 입력 시 키 반응. 파티·PC·포획 직후, 전체 표시, 10글자 선택.
- [2026-11-16-pet-quit-name-and-exp.md](2026-11-16-pet-quit-name-and-exp.md) — Implemented; 실제 앱 확인 완료 — 2026-11-16 사용자 요청: ⌘Q 종료, 펫 이름·경험치 바와 우클릭 토글.
- [2026-11-16-hgss-evolution-scene.md](2026-11-16-hgss-evolution-scene.md) — Implemented; 실제 앱 확인 완료 — 2026-11-16 사용자 요청: 진화 장면을 원작 HGSS 상태 기계·파티클·배경으로 재현.
- [2026-11-16-forced-evolution-flow.md](2026-11-16-forced-evolution-flow.md) — Implemented; 진화 시작 버튼·배지를 없애고 레벨업한 배틀 턴 직후/펫 클릭 시 장면이 자동으로 열린다. 여러 마리 연속 진화·닫기/다시 열기·야생 승리 후 진화를 2026-11-17 실제 앱에서 확인했다.
- [2026-11-15-badge-case-layout.md](2026-11-15-badge-case-layout.md) — Implemented; 실제 앱 화면 확인 남음 — 2026-11-15 사용자 요청: 배지 화면 레이아웃, 야생 출현 안내 문구.
- [2026-11-15-shop-quantity.md](2026-11-15-shop-quantity.md) — Implemented — 프렌들리숍 HGSS식 구매 수량 상자. 2026-11-17 실제 앱 클릭·확인·구매와 재실행을 확인했다.
- [2026-11-17-agent-activity-tool-wait.md](2026-11-17-agent-activity-tool-wait.md) — Implemented; 실제 앱 확인 남음 — 2026-11-17 사용자 결정: Claude의 긴 도구 실행 중(최대 11분) 펫 춤 유지.
- [2026-11-20-subagent-activity.md](2026-11-20-subagent-activity.md) — Implemented; 실제 앱 확인 남음 — 2026-11-20 사용자 결정: Claude·Codex 서브에이전트 작업도 펫 춤과 토큰 적립.
- [2026-11-17-agent-activity-user-wait.md](2026-11-17-agent-activity-user-wait.md) — Implemented; 실제 앱 확인 남음 — 2026-11-17 사용자 요청: 사용자에게 질문하고 답을 기다리는 세션은 춤에서 제외.
- [2026-11-17-agent-activity-permission-wait.md](2026-11-17-agent-activity-permission-wait.md) — Implemented; 실제 앱 확인 남음 — 2026-11-17 사용자 요청: 권한 승인 대기 중인 Claude 세션도 춤에서 제외.
- [2026-11-15-pc-storage.md](2026-11-15-pc-storage.md) — Verified — HGSS PC 보관함 분석과 로컬 CRUD. D1~D4 권장안 승인, 단계 1과 기본 벽지·박스 이름 표시 실제 앱 확인(2026-11-18), 변경 조작은 테스트로 갈음. 마킹은 2026-11-18 결정으로 범위 제외.

## 적용 범위·생명주기 확인 필요

아래 문서는 이행 전 서버 계약, 부분 대체, 구현/검증 범위 또는 상태 미통일을 포함한다. 미구현이라고 단정하지 말고 해당 모드의 현재 계약부터 확인한다. 상태를 자동 승인/완료로 바꾸지 않는다.

- [2026-10-31-local-token-usage-design.md](2026-10-31-local-token-usage-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-10-31-pokepet-bootstrap-design.md](2026-10-31-pokepet-bootstrap-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-01-gen4-kanto-battle-design.md](2026-11-01-gen4-kanto-battle-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-01-landing-page-design.md](2026-11-01-landing-page-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-02-monorepo-kotlin-server-design.md](2026-11-02-monorepo-kotlin-server-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-02-pokeailday-web-design-direction.md](2026-11-02-pokeailday-web-design-direction.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-02-polyglot-monorepo-orchestration-design.md](2026-11-02-polyglot-monorepo-orchestration-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-03-friendly-shop-items-design.md](2026-11-03-friendly-shop-items-design.md) — Implemented upstream; 정책 차이 기록
- [2026-11-03-github-account-game-save-sync-design.md](2026-11-03-github-account-game-save-sync-design.md) — Implemented; compile and contract checks passed
- [2026-11-03-hgss-party-popover-design.md](2026-11-03-hgss-party-popover-design.md) — Implemented; macOS build passed
- [2026-11-03-pokemon-roster-limit-design.md](2026-11-03-pokemon-roster-limit-design.md) — Implemented; server policy verification passed
- [2026-11-03-server-owned-game-policy-design.md](2026-11-03-server-owned-game-policy-design.md) — Roster, wild stats, ball purchases and capture commands implemented; remaining progression rules staged
- [2026-11-04-activity-and-localized-names.md](2026-11-04-activity-and-localized-names.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-game-keyboard.md](2026-11-04-game-keyboard.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-hgss-battle-animation.md](2026-11-04-hgss-battle-animation.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-hgss-gui-reproduction.md](2026-11-04-hgss-gui-reproduction.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-hgss-move-policy.md](2026-11-04-hgss-move-policy.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-local-move-learning.md](2026-11-04-local-move-learning.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-party-status-and-recovery-design.md](2026-11-04-party-status-and-recovery-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-pet-menu-alignment.md](2026-11-04-pet-menu-alignment.md) — Implemented; macOS Debug build passed; visual verification pending
- [2026-11-04-pixel-game-panel.md](2026-11-04-pixel-game-panel.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-server-wild-pokemon-design.md](2026-11-04-server-wild-pokemon-design.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-04-typed-game-state.md](2026-11-04-typed-game-state.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-05-account-lifecycle.md](2026-11-05-account-lifecycle.md) — Implemented; backend tests/lint/contract and macOS build passed; authenticated UI walkthrough pending
- [2026-11-05-account-provider-ui.md](2026-11-05-account-provider-ui.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-05-hgss-party-cards.md](2026-11-05-hgss-party-cards.md) — Partially verified (gender policy pending)
- [2026-11-05-item-use-flow.md](2026-11-05-item-use-flow.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-05-move-information.md](2026-11-05-move-information.md) — Implemented; 31 domain tests and Debug build passed; UI walkthrough pending
- [2026-11-05-recovery-item-research.md](2026-11-05-recovery-item-research.md) — PP sale policy approved; local revival medicines implemented under the 2026-11-08 spec
- [2026-11-06-battle-scene-and-remaining-abilities.md](2026-11-06-battle-scene-and-remaining-abilities.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-06-korean-display-names.md](2026-11-06-korean-display-names.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-06-learning-panel-and-starter-baseline.md](2026-11-06-learning-panel-and-starter-baseline.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-06-local-ability-effects.md](2026-11-06-local-ability-effects.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-06-local-move-effects.md](2026-11-06-local-move-effects.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-07-hgss-original-move-animations.md](2026-11-07-hgss-original-move-animations.md) — Status 표기 없음 — 원문 승인/범위 확인
- [2026-11-09-fainted-battle-idle.md](2026-11-09-fainted-battle-idle.md) — Partially superseded: in-battle automatic replacement is replaced by manual faint replacement, approved by the subsequent user request. Other faint/desktop presentation remains verified within documented scope on 2026-11-09. Approved by user's screenshots, opponent-stutter report and explicit healthy-representative fallback request.
- [2026-11-09-hgss-gym-prize-money.md](2026-11-09-hgss-gym-prize-money.md) — Implemented — 상금·지급 순서와 한국어 영상의 지급 어휘 대조를 반영했다. 이름 생략·자동 줄바꿈은 앱용 차이이며, 한국판 일반 분기 msg33의 전체 텍스트 추출/직접 화면 검증은 남아 있다.
- [2026-11-09-hgss-multi-hit-playback.md](2026-11-09-hgss-multi-hit-playback.md) — Implemented; domain/runtime verified and native UI sampled. Full original pixel/timing parity remains open. User requested continuation of the demonstrated multi-hit correction and native verification. This implements the existing approved original-animation requirement.

- [2026-11-12-public-release-assets.md](2026-11-12-public-release-assets.md) — implementing
- [2026-11-23-offline-save-and-trade-protection.md](2026-11-23-offline-save-and-trade-protection.md) — Implemented — 교환 수신 검증과 조작 제시 트레이너 차단, 읽을 수 없는 세이브 안내, 호환 표본. 설치별 키는 로컬 브랜치에 보류했고 불러오기 기술 검사·QA 분리·키 복구는 남아 있다.
