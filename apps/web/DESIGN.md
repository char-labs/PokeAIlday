---
name: PokeAIlday 랜딩
description: 종이 위에 펼친 DS와 조우 화면 색띠로 보여 주는 픽셀 포켓몬 펫 다운로드 페이지
colors:
  forest-accent: "#376c53"
  forest-accent-deep: "#2b5843"
  heading-green: "#37724d"
  ember-gold: "#f5ce6a"
  alert-red: "#c0392b"
  ink: "#293c36"
  ink-muted: "#46534b"
  paper: "#f4f1dd"
  window-cream: "#fffdf0"
  sage-line: "#b8bf9f"
  soon-cream: "#ecead6"
  field-sage: "#c8dea5"
  device-body: "#293c36"
  device-edge: "#17231f"
  night-page: "#141c33"
  night-text: "#e9ecd6"
  night-muted: "#b6bfcd"
  night-heading: "#a9dca0"
  night-rule: "#3a4665"
  night-device: "#0d1226"
typography:
  display:
    fontFamily: "Galmuri, monospace"
    fontSize: "clamp(36px, 4.2vw, 58px)"
    fontWeight: 700
    lineHeight: 1.35
    letterSpacing: "-0.03em"
  headline:
    fontFamily: "Galmuri, monospace"
    fontSize: "clamp(28px, 3vw, 40px)"
    fontWeight: 700
    lineHeight: 1.35
    letterSpacing: "-0.02em"
  title:
    fontFamily: "Galmuri, monospace"
    fontSize: "18px"
    fontWeight: 700
    lineHeight: 1.4
  body:
    fontFamily: "Galmuri, monospace"
    fontSize: "17px"
    fontWeight: 400
    lineHeight: 1.6
  label:
    fontFamily: "Galmuri, monospace"
    fontSize: "13px"
    fontWeight: 700
    lineHeight: 1.4
rounded:
  none: "0px"
  device: "16px"
spacing:
  page-gutter: "24px"
  section: "112px"
  content-max: "1200px"
components:
  button-primary:
    backgroundColor: "{colors.ember-gold}"
    textColor: "{colors.ink}"
    rounded: "{rounded.none}"
    padding: "0 18px"
    height: "44px"
  platform-ready:
    backgroundColor: "{colors.forest-accent}"
    textColor: "{colors.window-cream}"
    rounded: "{rounded.none}"
    padding: "10px 16px"
    height: "64px"
  platform-ready-hover:
    backgroundColor: "{colors.forest-accent-deep}"
  platform-soon:
    backgroundColor: "{colors.soon-cream}"
    textColor: "{colors.ink-muted}"
    rounded: "{rounded.none}"
    padding: "10px 16px"
    height: "64px"
  game-dialog:
    backgroundColor: "{colors.window-cream}"
    textColor: "{colors.ink}"
    rounded: "{rounded.none}"
    padding: "12px 40px 12px 16px"
  site-notice:
    backgroundColor: "{colors.ember-gold}"
    textColor: "{colors.ink}"
    typography: "{typography.label}"
  ds-device:
    backgroundColor: "{colors.device-body}"
    rounded: "{rounded.device}"
    padding: "18px 18px 14px"
---

# Design System: PokeAIlday 랜딩

## Overview

**Creative North Star: "종이 위에 펼친 DS"**

사용자가 거부한 다크 SaaS 구성을 대체한 게임 메뉴 세계다. 한글 픽셀 글꼴 Galmuri11과 실제 HGSS 스프라이트를 쓰고, 종이색 바탕 위에 게임 창(이중 테두리 대화창, 사각 버튼, 3px 그림자)을 얹는다. 첫 화면은 왼쪽 소개와 오른쪽에 펼친 DS다. 위 화면은 필드·포켓몬·대사 창이고, 아래 화면은 포켓몬 고르기와 운영체제별 받기 칸(macOS 바로 받기, Windows 시험판 받기)이다.

첫 화면, 다운로드 띠, DS 위 화면, 그림 장면은 포켓몬 조우 화면의 구도를 빌린 가로 색띠와 풀 받침을 배경으로 쓴다. 게임 이미지를 옮기지 않고 이 프로젝트에서 새로 그렸다. 읽는 구간(소개 글, 지원 표, 가이드, 소식, FAQ)은 종이 바탕 그대로 두어 읽기를 방해하지 않는다. 라이트가 기본이고 밤 모드에서는 같은 페이지가 별이 뜬 남색 하늘 아래로 바뀐다.

**Key Characteristics:**
- 모서리는 각지고(0px), 둥근 것은 DS 몸체와 앱 아이콘 타일(16px)뿐이다.
- 깊이는 흐림 없는 3px 오프셋 그림자와 2–3px 선으로 만든다.
- 이미지는 모두 `image-rendering: pixelated`로 픽셀을 살린다.
- 게임 창은 밤에도 밝은 창(#fffdf0 바탕, #293c36 글자)으로 남는다.
- 모션은 포켓몬을 고를 때 스프라이트가 튀어나오는 한 번, 대화창 ▼ 깜빡임, 가이드 장면의 단계 연출뿐이다. 모두 `steps()`로 끊어 움직이고 모션 감소 설정에서 끈다. 픽셀 컷신은 화면에 처음 들어올 때 한 번만 재생하고 마지막 그림에 멈춘다(달리는 피카츄만 3초 뛴다). 끈 상태에서도 장면이 읽히도록 마지막 그림을 기본 상태로 둔다.

## Colors

종이색과 짙은 숲색 잉크 위에 녹색 하나와 금색 하나만 강조로 쓰는 차분한 게임 팔레트다.

### Primary
- **숲 녹색** (forest-accent): 지금 받을 수 있는 macOS 받기 칸, 현재 언어 표시, 열린 상태 강조. 눌러서 진행하는 곳에만 쓴다. hover는 forest-accent-deep.
- **제목 녹색** (heading-green): 큰 제목의 두 번째 줄 강조.

### Secondary
- **불씨 금색** (ember-gold): 헤더 다운로드 버튼과 맨 위 알림 띠, 레벨 표시. 페이지에서 가장 먼저 눈에 띄어야 하는 한두 곳에만 쓴다.

### Neutral
- **잉크** (ink): 본문, 테두리, 그림자. 라이트 모드의 모든 선과 그림자는 이 색이다.
- **흐린 잉크** (ink-muted): 날짜·버전 같은 짧은 메타 줄과 준비 중 칸 글자에만 쓴다. 본문에는 쓰지 않는다.
- **종이** (paper): 페이지 바탕.
- **창 크림** (window-cream): 대화창, 지원 표, DS 화면, 상태 창 같은 게임 창 바탕.
- **세이지 선** (sage-line): 점선 구분선과 약한 경계.
- **준비 중 크림** (soon-cream): Windows 준비 중 점선 칸 바탕.
- **필드 세이지** (field-sage): 선택된 파티 칸. 밤에도 이 값을 고정해 글자가 읽히게 한다.
- **밤 팔레트**: 바탕 night-page, 본문 night-text, 보조 night-muted, 제목 강조 night-heading, 점선 night-rule, DS 몸체 night-device. `html[data-theme="night"]`에서 페이지 토큰만 바뀐다.

### 조우 색띠
`--bands`는 경계가 딱 끊기는 12단 색 단계다. 라이트는 위 청록 하늘(#b9ece4~#eaf6d6)에서 아래 풀밭(#c5e6a0~#9bcf77)으로, 밤은 남색(#141c33)에서 보라(#303566)를 거쳐 짙은 청록 풀밭(#18323f)으로 내려간다. 풀 받침은 `public/scene/platform-day.svg`(주황 테두리, 녹색 타원, 픽셀 풀잎)와 `platform-night.svg`(청회색 테두리, 청록 타원)다.

### Named Rules
**The Lit Window Rule.** 게임 창(대화창·지원 표·DS 화면·상태 창)은 테마와 관계없이 창 크림 바탕에 잉크 글자다. 밤 모드는 페이지만 어두워진다.

**The Full Ink Rule.** 색띠 위 글자는 보조색 없이 본문색으로 쓴다(`.stage`, `.download` 안에서 `--text-muted: var(--text)`). 줄무늬 위 회색 글자는 대비가 무너진다.

## Typography

**Display Font:** Galmuri11-Bold (with monospace)
**Body Font:** Galmuri11 regular (with monospace)

**Character:** 한 가족의 픽셀 글꼴을 굵기 두 개로만 쓴다. 게임 메뉴처럼 또박또박하고, 굵기 대비로만 위계를 만든다.

### Hierarchy
- **Display** (700, clamp(36px, 4.2vw, 58px), 1.35): 첫 화면 제목. `text-wrap: balance`, `word-break: keep-all`.
- **Headline** (700, clamp(28px, 3vw, 40px), 1.35): 섹션 제목.
- **Title** (700, 18px, 1.4): 소개 세 열 제목, 가이드 단계 이름.
- **Body** (400, 17px, 1.6): 본문. 700px 이하에서는 14px.
- **Label** (700, 13–15px): 알림 띠 꼬리표, 버튼, 표 머리, 메뉴, 날짜·버전 메타.

### Named Rules
**The Two Weights Rule.** 본문은 regular(400), 제목·메뉴·버튼·표 머리·게임 창 이름·FAQ 질문은 실제 Bold 파일(700)이다. 굵은 글꼴을 본문 전체에 쓰면 너무 무겁다. 합성 볼드와 글자 외곽선은 쓰지 않는다.

**The Smooth Pixel Rule.** `-webkit-font-smoothing: none`으로 글꼴 매끄럽게 처리를 끄지 않는다. 획이 실처럼 가늘어져 읽기 어렵다.

## Layout

본문 폭은 `min(1200px, 100% - 48px)` 가운데 정렬이고, 섹션 사이 위 여백은 112px다. 1000px 이하에서는 첫 화면이 한 열이 되고, 헤더의 섹션 메뉴가 아랫줄로 내려가고, 밤 별을 끈다. 세로로 길어진 첫 화면과 다운로드 띠는 색띠를 아래쪽에 고정 높이(첫 화면 1100px, 다운로드 440px)로 붙이고 그 위는 맨 위 하늘색(`--sky-top`) 한 색으로 채워, 줄무늬가 제목과 본문을 가로지르지 않게 한다. 420px 이하에서는 섹션 메뉴를 가로 스크롤 대신 줄바꿈해 FAQ가 화면 밖으로 숨지 않게 한다. 글 안의 링크(사용 가이드 보기, 앱 다운로드)도 터치 높이 44px를 지킨다. 700px 이하에서는 헤더가 브랜드, 언어·테마, 섹션 메뉴의 세 줄로 나뉘고 헤더의 다운로드 버튼을 숨긴다. 지원 표는 칸마다 라벨이 붙은 세로 묶음으로 바뀌고 파티 선택은 3열 2행이 된다. 주요 터치 높이는 44px 이상이다.

섹션마다 틀을 바꾼다. 같은 "왼쪽 제목·오른쪽 목록" 틀을 반복하지 않는다.
- **소개:** 제목 아래 작업→경험치→레벨업 그림 장면 세 칸과 세 열 설명
- **지원 표:** 이중 테두리 창 하나
- **설치 가이드(`/guide/` 첫 장):** 왼쪽 큰 장면 창 하나와 오른쪽 이중 테두리 메뉴 창. 메뉴의 ▶ 커서 줄(필드 세이지 바탕)이 고른 단계를 장면이 연출한다. 처음 화면에 들어오면 세 단계를 한 번 차례로 보여 주고, 마우스를 올리거나 누르거나 초점을 옮기면 방문자가 고른 단계에 머문다. 단계 번호(01·02·03)는 쓰지 않는다. 받기 버튼은 1단계 줄에 있다.
- **가이드 장:** 왼쪽에 앱 영상(7), 오른쪽에 제목·설명·순서(6)를 둔다. 1000px 이하에서는 영상이 위로 온다. 순서가 있는 조작이라 장 안에서는 숫자를 쓴다. 키는 크림색 키 모양(`kbd`)으로 쓰고, 조사와 떨어져 줄바꿈되지 않게 인라인으로 둔다.
- **게임 화면:** 왼쪽에 위아래 두 화면 배틀, 오른쪽에 글과 들판 영상. 1100px 이상에서 두 영상의 아래쪽이 맞는다. 1000px 이하는 한 열
- **업데이트 소식과 FAQ:** 나란히 두 열
- **다운로드:** 색띠 위 제목, 받기 칸, 설치 도움말 순서

## Elevation & Depth

흐림 없는 오프셋 그림자로 깊이를 만드는 평면 픽셀 세계다. 예외는 DS 몸체 하나로, 종이 위에 놓인 물건처럼 부드러운 그림자를 받는다.

### Shadow Vocabulary
- **픽셀 들림** (`box-shadow: 3px 3px 0 var(--edge)`): 버튼, 받기 칸, 그림 장면 창. 누를 수 있거나 화면처럼 보이는 것에 쓴다.
- **큰 들림** (`box-shadow: 4px 4px 0 var(--edge)`): 강조된 단일 창.
- **DS 그림자** (`box-shadow: 0 28px 48px -24px rgba(10, 20, 16, 0.55)`): DS 몸체 전용.

### Named Rules
**The Hard Shadow Rule.** 흐림 반경이 있는 그림자는 DS 몸체에만 쓴다. 나머지는 모두 흐림 0의 오프셋 그림자다.

## Shapes

모서리는 기본적으로 직각이다. 테두리는 2–3px 실선이고, 게임 창은 6px 이중 테두리(`6px double`)다. 준비 중인 것은 점선 테두리로 표시한다. 둥근 모서리는 DS 몸체와 앱 아이콘 타일(16px)에만 있다. 화살표와 다운로드 표시는 `clip-path` 다각형 픽셀 모양으로 그린다.

## Components

### Buttons
- **Shape:** 직각(0px), 2px 잉크 테두리, 최소 높이 44px.
- **Primary:** 금색 바탕, 잉크 글자, 3px 오프셋 그림자. 헤더 다운로드와 "PokeAIlday 열기"에 쓴다.
- **Hover / Focus:** hover는 위로 2px 올라간다. 포커스는 3px 본문색 윤곽선(밤에는 금색)에 3px 간격.

### 운영체제 받기 칸 (Signature)
- **macOS (준비됨):** 숲 녹색 바탕, 크림 글자, 3px 잉크 테두리와 오프셋 그림자, 픽셀 화살표. 운영체제 이름을 굵게, 동작("앱 다운로드", 칩을 알면 "Apple Silicon용 앱 다운로드")을 그 아래에 쓴다. 방문자에게 보이는 글에는 "DMG" 대신 "앱"이나 "설치 파일"을 쓴다.
- **Windows:** 시험판 주소가 있으면 macOS 칸과 같은 받기 버튼이다. 주소가 없을 때는 준비 중 크림 바탕, 흐린 잉크 글자, 점선 테두리. 누를 수 없고 커서도 바뀌지 않는다.
- 첫 화면 DS 아래 화면과 맨 아래 다운로드 띠에 같은 짝으로 나온다. macOS만 지원하는 페이지처럼 보이지 않게 두 칸을 늘 함께 둔다.

### 대화창 (Signature)
- 창 크림 바탕, 6px 이중 잉크 테두리, 오른쪽 아래 ▼ 깜빡임. 포켓몬 대사(반말)만 담고 제품 안내 문구와 섞지 않는다.

### DS (Signature)
- 16px 둥근 몸체, 위 화면(제목 줄, 조우 색띠 필드와 받침 위 포켓몬, 대화창), 경첩, 아래 화면(포켓몬 6마리 선택, 받기 칸). 선택 버튼은 이름과 `aria-pressed`를 갖는다. 실제 앱 화면은 아래 게임 화면 영상이 보여 준다.
- 위 화면에서 포켓몬을 고르면 스프라이트의 아래쪽 투명 여백을 표시 크기에 맞게 보정해, 정지한 포켓몬의 아랫부분이 풀 받침 중심에 닿도록 한다.

### 그림 장면
- 높이 164px의 창에 3px 테두리와 오프셋 그림자를 준다. 바탕은 조우 색띠 대신 하늘과 풀 두 색(`--scene-ground`)이라 첫 화면보다 조용하다. 장면 사이 점선 화살표는 두지 않는다. 안에는 픽셀 컷신이 들어간다(`cutscenes.tsx`). 소개 경로는 160×72 격자로, 터미널이 한 줄씩 타이핑되고 토큰 조각이 달리는 피카츄에게 날아가며, EXP 막대로 조각이 들어와 칸 단위로 차고 +128이 떠오르며, 받침 위 피카츄 주위로 빛이 터지고 Lv.12 꼬리표가 Lv.13으로 바뀐다. 소개 경로 컷신은 화면에 들어올 때까지 기다린다(`play-when-visible.tsx`). 그 아래 세 단은 아이콘과 구분선 없이 제목과 글만 둔다. 가이드 장면은 192×112 격자의 픽셀 컷신이다(SVG, `shape-rendering: crispEdges`, 색은 페이지 토큰). 1단계는 받침 위 피카츄가 있는 브라우저 창의 DMG 버튼을 커서가 누르면 몬스터볼이 아이템이 놓인 Dock에 꽂히고 진행 막대가 찬다. 2단계는 PokeAIlday 설치 창에서 커서가 앱 타일을 응용 프로그램 폴더로 끌어다 놓고 폴더가 반짝인다. 3단계는 ▼ 커서가 몬스터볼 세 개를 훑고 가운데 볼이 흔들리다 섬광과 함께 파이리가 받침 위에 나오고 ! 말풍선이 뜬다. 컷신은 5–6초 동안 한 번 재생하고 마지막 그림에 멈춘다. 단계를 바꾸면 그 단계 장면이 처음부터 다시 재생된다. 로띠 같은 벡터 보간 라이브러리는 도트를 뭉개므로 쓰지 않는다. 장식이라 `aria-hidden`이고 밤 모드에서 함께 바뀐다.

### 게임 화면 영상
- 앱의 화면 코드가 그린 영상(`footage.tsx`)만 쓴다. 3px 테두리와 오프셋 그림자 안에 영상을 두고, 재생·멈추기 버튼은 게임 화면을 가리지 않게 영상 아래 44px 띠에 둔다. 영상 아래 설명 문구는 달지 않고 접근성 이름으로 알린다.
- 화면에 보일 때만 내려받아 소리 없이 반복한다. 방문자가 멈춘 영상은 스크롤해도 멈춘 채로 둔다. 움직임 줄이기에서는 정지 화면으로 시작하고 버튼을 누를 때만 움직인다.

### 업데이트 소식 페이지
- 0.4·0.3처럼 앞 두 자리로 묶는다. 왼쪽 열은 버전 묶음 숫자, 제목, 영상이 스크롤을 따라 머물고 오른쪽 열은 버전별 바뀐 점 목록이다. 1000px 이하는 한 열로 쌓는다.

### Navigation
- 헤더 왼쪽은 브랜드와 굵은 섹션 링크다. 오른쪽은 차례로 테마 스위치(해·달 픽셀 트랙, `role="switch"`), 언어 버튼(한국어 `언어`, 영어 `Language`), 다운로드 버튼이다. 언어와 다운로드 버튼은 같은 목록 창(`header-menu.tsx`)을 열고, 목록은 Esc·바깥 클릭·포커스 이탈로 닫힌다. 언어 목록은 현재 언어를 녹색 바탕과 `aria-current`로 표시한다. 다운로드 목록은 맨 위에 읽은 컴퓨터를 한 줄로 알리고, 맞는 항목은 필드 세이지 바탕과 잉크색 "이 컴퓨터" 꼬리표로, 준비 중인 항목은 흐린 잉크 글자로 보인다.

### 알림 띠
- 금색 바탕, 잉크 아래 선, 잉크 바탕 꼬리표("알림"), 굵은 링크. 오른쪽 위 X는 좁은 화면에서도 본문과 나뉘고 44×44px 영역으로 누를 수 있다. `messages.ts`의 `siteNotice`가 null이면 나오지 않는다.

## Do's and Don'ts

### Do:
- **Do** 모든 스프라이트와 그림에 `image-rendering: pixelated`를 준다.
- **Do** 색띠 위 글자는 본문색으로 쓴다(The Full Ink Rule).
- **Do** macOS와 Windows 받기 칸을 늘 짝으로 둔다.
- **Do** 새 배경 그림은 이 프로젝트에서 새로 그리고, 게임 이미지를 옮기지 않는다.
- **Do** 모션 감소 설정에서 스프라이트 튀어나옴, ▼ 깜빡임, 가이드 장면 연출과 자동 진행을 끈다.

### Don't:
- **Don't** 다크 SaaS 구성(어두운 그라디언트 바탕, 유리 카드, 둥근 큰 카드 격자)으로 되돌리지 않는다.
- **Don't** 본문 전체를 Bold로 쓰거나 글꼴 매끄럽게 처리를 끄지 않는다.
- **Don't** 흐림 있는 그림자를 DS 몸체 밖에서 쓰지 않는다.
- **Don't** 같은 "왼쪽 제목·오른쪽 목록" 섹션 틀을 반복하지 않는다.

## Korean voice

기능 설명은 짧고 구체적인 해요체. CLI·토큰·XP 같은 대상 사용자에게 익숙한 용어는 유지한다. 모험이라는 추상어를 모든 섹션에서 반복하지 않는다. 캐릭터 대사는 반말로 분리하고 제품의 실제 상태 안내와 혼동하지 않는다. 공개 배포 전에는 즉시 설치가 가능하다고 표현하지 않는다.

## 비영리 운영 안내

푸터에 비공식·비영리 팬 프로젝트임을 상시 표시한다. 광고·유료 판매·인앱 결제·후원을 포함해 어떠한 방식으로도 수익을 창출하지 않는다는 운영 원칙과 권리 귀속을 함께 명시한다. FAQ의 공식 서비스 여부 답변에도 같은 내용을 유지한다. 비영리 운영을 저작권 허가나 법적 면책으로 표현하지 않는다.

## Share image and icons

Link previews use a 1200×630 OG/Twitter image per language (`/og-image.png`, `/en/og-image.png`): the paper background, the bold Galmuri brand with a small framed platform note (`platformNote`, "macOS · Windows beta"), the hero copy in a framed dialog box, and the six landing sprites on the field band. The favicon (`/icon.png`, transparent 32px) and Apple touch icon (`/apple-icon.png`, 180px on the paper colour) use the Poké Ball item sprite. All four are rendered at build time by `src/app/share-image.tsx` from `public/sprites` and the Galmuri fonts, so the internal build uses its restored sprites and the public source uses its generated replacements; no image files are committed. Sprites are drawn through SVG with nearest-neighbour scaling to keep pixels sharp. Files use `.png` paths so plain static hosting serves `image/png`, and absolute URLs use the production domain `https://pokeailday.vercel.app`.

## 검증 기록

한국어·영어 정적 페이지의 데스크톱·모바일 Chrome 렌더링을 확인했다. 2026-11-10 Playwright로 320–1440px 뷰포트와 두 언어 스크린샷을 확인했고 근거는 [웹 다국어 사양](../../docs/archive/specs/2026-11-10-web-localization.md)에 있다. 2026-12-07 재구성은 [DS·밤 모드 재구성 사양](../../docs/specs/2026-12-07-web-redesign-ds-night.md)에 기록한다. 실물 휴대폰 검증은 하지 않았다.

## GitHub 프로필 편집기

기존 README 미리보기 아래에서 **README 꾸미기**를 열면 밝은 게임 창 안에 템플릿·정렬과 결과가 나란히 놓인다. 880px 이하에서는 조작부터 세로로 놓는다. 기본·작게·트레이너는 GIF 폭을 각각 640·320·480px로 설정한다. 예시 표시는 실제 프로필과 구분하고, 이 기기에서 연 GIF는 브라우저 밖으로 보내지 않는다. 사용자는 앱이 관리하는 주석과 Mac 식별자를 그대로 둔 채 이미지가 든 `<div>` 부분만 교체한다. 편집기에서 GitHub 저장소를 직접 수정하지 않는다.

기본 정적 빌드는 로그인 없이 동작한다. 별도 클라우드 빌드(`NEXT_PUBLIC_CLOUD_ENABLED=1 make web-build`)에서는 같은 HTTPS 출처의 `/v1` API, 서버의 `GITHUB_WEB_LOGIN_ENABLED=true`, 해당 출처의 `/v1/auth/github/callback`과 `/v1/auth/google/callback` 설정이 필요하다. 웹에서 GitHub 또는 Google로 로그인하면 대시보드 전용 세션을 만든다. Google만 연결한 계정에는 GitHub 미연결 상태를 표시하고 저장소 링크와 공개 GIF 조회를 숨긴다. 일회용 코드는 URL 조각에서 즉시 지우고 세션 토큰은 탭 메모리에만 둔다. 로그인한 사람의 공개 GIF는 버튼을 누른 경우에만 GitHub에서 읽는다. 계정에는 템플릿과 정렬만 저장한다. 온라인 전적을 넣는 선택은 저장하지 않으며 트레이너 카드에서 직접 선택한 경우에만 당시 전적을 HTML에 담는다. 서버에 연결하지 못해도 열어 둔 편집기에서 템플릿을 바꾸고 HTML을 복사할 수 있다.

## 로그인 화면

한국어 `/login/`과 영어 `/en/login/`은 항상 정적으로 빌드한다. 일반 웹 로그인은 대시보드가 활성화된 같은 출처에서만 시작한다. 편집하던 템플릿과 정렬은 현재 탭에서 복구한다.

Mac 앱은 URL 조각에 43자 시도 ID(`#attempt=…`)를 담는다. 이미 로그인한 계정에 다른 방법을 추가할 때만 `&provider=github` 또는 `&provider=google`을 붙이고 지정한 방법만 표시한다. 앱 요청은 빌드 시 정한 HTTPS `NEXT_PUBLIC_API_ORIGIN`이 있어야 하며, 사용자가 버튼을 누른 뒤에만 해당 API로 이동한다. 운영용 사설 API를 공개하는 프록시는 추가하지 않는다. 기본 빌드에서는 버튼을 끄고 로컬 게임을 계속할 수 있다고 안내한다.

로그인과 계정 연결 버튼은 [Google G](https://www.gstatic.com/images/branding/productlogos/googleg/v6/24px.svg)와 [GitHub Invertocat](https://github.com/logos)의 공식 SVG를 `public/auth/`에서 불러온다. 버튼의 텍스트가 접근 가능한 이름을 제공하므로 로고의 대체 텍스트는 비운다.

로그인 화면은 URL 조각을 주소창에서 제거하고 분석 이벤트를 보내지 않는다. Vercel의 두 로그인 경로에 `Referrer-Policy: no-referrer`와 `Cache-Control: no-store`를 지정한다. 잘못된 요청은 일반 로그인으로 전환하지 않는다. 로그인으로 게임 업로드나 GitHub 저장소 쓰기 권한이 생기지 않는다.

검증은 루트에서 Node 24로 `node --test apps/web/tests/*.test.mjs`를 실행한다.
