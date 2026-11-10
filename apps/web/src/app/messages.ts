export type Locale = "ko" | "en";

const ko = {
  skip: "본문으로 건너뛰기",
  home: "PokeAIlday 홈",
  mainNavigation: "주 메뉴",
  aboutLink: "서비스 소개",
  guideLink: "사용 가이드",
  heroTitle: "내 AI 작업 공간에",
  heroAccent: "포켓몬이 찾아왔다.",
  heroBody: "Claude Code나 Codex로 포켓몬과 함께 작업해보세요.",
  heroCompanion: "Mac 화면에서 함께하는 데스크톱 펫, PokeAIlday.",
  viewGuide: "사용 가이드 보기 →",
  desktopSupport: "Claude Desktop·ChatGPT 앱도 지원해요.",
  inventoryLabel: "모험의 아이템",
  inventoryTitle: "모험 속 아이템",
  pokeBall: "몬스터볼",
  greatBall: "슈퍼볼",
  ultraBall: "하이퍼볼",
  potion: "상처약",
  superPotion: "좋은상처약",
  fullHeal: "만병통치제",
  routeWork: "AI로 작업하기",
  routeXP: "경험치 쌓기",
  routeLevel: "포켓몬 레벨업",
  routeAbout: "모험 안내 ↓",
  aboutTitle: "AI와 작업한 만큼,",
  aboutAccent: "포켓몬 경험치도.",
  aboutBody:
    "쓰던 AI 도구를 그대로 쓰세요. 활동에 따라 포켓몬의 경험치를 쌓을 수 있어요.",
  tokensTitle: "쓴 토큰을 경험치로",
  tokensBody:
    "Claude Code와 Codex CLI의 로컬 세션 로그에서 토큰 활동을 읽고 XP에 반영해요. 하위 에이전트와 병렬 세션의 활동도 합산하고 이미 읽은 기록은 다시 세지 않아요.",
  desktopTitle: "데스크톱 앱은 사용 활동에 따라",
  desktopBody:
    "Claude Desktop과 ChatGPT 앱에서는 앱 활성·유휴 상태를 바탕으로 제한된 동행 XP를 받아요. 앱을 켜놓기만 한 시간은 계속 보상하지 않아요.",
  privacyTitle: "PokeAIlday는 프롬프트 내용을 수집하지 않아요.",
  privacyBody:
    "프롬프트, 응답, 소스 코드와 원시 CLI 로그는 업로드하지 않아요. 계정에 연결하면 게임 상태와 활동 크레딧을 동기화해요.",
  supportTitle: "어떤 활동으로 인식되나요??",
  supportLabel: "도구별 지원 범위",
  toolColumn: "사용하는 도구",
  growthColumn: "성장의 기준",
  noteColumn: "알아둘 점",
  cliActivity: "로컬 토큰 활동",
  cliNote: "세션 로그의 활동을 XP로 반영",
  desktopActivity: "앱 활성·유휴 상태에 따른 동행 활동",
  desktopNote:
    "로그인과 온라인 상태가 필요해요. 요청별 토큰과 실제 답변 생성 여부는 감지하지 않아요.",
  guideTitle: "시작하는 방법",
  guideBody: "새 터미널 명령을 외울 필요 없어요.",
  guideRelease: "공개 릴리스가 준비되면 Mac에 앱을 설치해 시작하세요.",
  releaseLink: "배포 상태 확인 ↗",
  getDMG: "DMG 받기",
  getDMGBody:
    "아래 다운로드 영역에서 공개 배포 상태를 확인하세요. 릴리스가 준비되면 설치 파일과 버전 정보를 안내할게요.",
  moveApp: "응용 프로그램 폴더로 이동",
  moveAppBody: "DMG를 열고 PokeAIlday를 응용 프로그램 폴더로 옮겨주세요.",
  openApp: "앱을 열고 평소처럼 작업하기",
  openAppBody:
    "앱의 연결 안내를 따라 설정하세요. 계정을 연결하면 게임 상태를 동기화해요. 데스크톱 동행 활동에는 로그인과 온라인 상태가 필요해요.",
  faqTitle: "자주 묻는 질문",
  faqTokensQuestion: "Claude Desktop과 ChatGPT의 토큰도 측정하나요?",
  faqTokensAnswer:
    "일반 대화의 요청별 토큰은 자동으로 측정하지 않아요. 앱 활성·유휴 상태에 따라 제한된 동행 XP를 받을 수 있어요. 실제로 답변을 생성했는지는 감지하지 않아요.",
  faqPrivacyQuestion: "코드나 대화 내용이 서버로 전송되나요?",
  faqPrivacyAnswer:
    "프롬프트, 응답, 소스 코드, 원시 CLI 로그는 업로드하지 않아요. 계정에 연결하면 게임 상태와 활동 크레딧을 별도로 동기화해요.",
  faqInstallQuestion: "지금 바로 설치할 수 있나요?",
  faqInstallAnswer:
    "현재 이 페이지의 공개 DMG 다운로드는 준비 중이에요. 검증된 공개 릴리스가 준비되면 다운로드 링크와 버전, 지원 macOS 및 체크섬을 안내할게요.",
  faqOfficialQuestion: "공식 서비스인가요?",
  faqOfficialAnswer:
    "PokeAIlday는 비공식·비영리 팬 프로젝트예요. 광고, 유료 판매, 인앱 결제, 후원 등 어떠한 방식으로도 수익을 창출하지 않아요. 관련 상표와 저작권은 각 권리자에게 귀속됩니다.",
  downloadTitle: "지금은 출시 준비 중이에요.",
  downloadBody: "macOS 공개 DMG를 준비하고 있어요.",
  downloadNews: "배포 소식과 개발 현황은 GitHub에서 확인하세요.",
  downloadStatus: "공개 다운로드 준비 중",
  githubDevelopment: "GitHub에서 개발 현황 보기",
  downloadNote: "설치 파일과 지원 버전은 공개 릴리스가 준비되면 안내할게요.",
  footerUnofficial: "PokeAIlday는 비공식·비영리 팬 프로젝트입니다.",
  footerNonprofit:
    "광고, 유료 판매, 인앱 결제, 후원 등 어떠한 방식으로도 수익을 창출하지 않습니다.",
  footerRights: "관련 상표와 저작권은 각 권리자에게 귀속됩니다.",
  languageLabel: "언어",
  description: "AI와 함께하는 작업에 반응하고 성장하는 macOS 데스크톱 펫",
  downloadMenu: {
    button: "다운로드",
    status: "배포 상태 확인",
  },
  preview: {
    title: "포켓몬을 만나보세요",
    badge: "웹 미리보기",
    fieldNote: "아래에서 포켓몬을 골라보세요.",
    pickerLabel: "미리 볼 포켓몬 선택",
    buttonLabel: "{name} 미리보기",
    caption: "포켓몬을 골라보는 웹 미리보기예요. 실제 앱 화면은 아니에요.",
    party: [
      {
        id: "001",
        name: "이상해씨",
        type: "풀 / 독",
        text: "가끔씩 숲을 보는 건 어때?",
      },
      {
        id: "004",
        name: "파이리",
        type: "불꽃",
        text: "오늘도 불태워볼까?",
      },
      {
        id: "007",
        name: "꼬부기",
        type: "물",
        text: "세수 한 번 하고 다시 작업해보자!",
      },
      {
        id: "025",
        name: "피카츄",
        type: "전기",
        text: "새로운 아이디어가 떠올랐어? 번개처럼 움직여보자!",
      },
      {
        id: "133",
        name: "이브이",
        type: "노말",
        text: "오늘도 진화할 준비되었지?\n어떤 진화를 할 지 궁금해!",
      },
      {
        id: "143",
        name: "잠만보",
        type: "노말",
        text: "빌드 끝나면 깨워줘…",
      },
    ],
  },
};

export type SiteCopy = typeof ko;

const en: SiteCopy = {
  skip: "Skip to content",
  home: "PokeAIlday home",
  mainNavigation: "Main navigation",
  aboutLink: "About",
  guideLink: "Guide",
  heroTitle: "Your AI workspace,",
  heroAccent: "now with Pokémon.",
  heroBody: "Work alongside Pokémon with Claude Code or Codex.",
  heroCompanion: "PokeAIlday is your desktop pet companion on Mac.",
  viewGuide: "Read the guide →",
  desktopSupport: "Also supports Claude Desktop and ChatGPT.",
  inventoryLabel: "Adventure items",
  inventoryTitle: "Items for the journey",
  pokeBall: "Poké Ball",
  greatBall: "Great Ball",
  ultraBall: "Ultra Ball",
  potion: "Potion",
  superPotion: "Super Potion",
  fullHeal: "Full Heal",
  routeWork: "Work with AI",
  routeXP: "Earn XP",
  routeLevel: "Level up your Pokémon",
  routeAbout: "Explore the journey ↓",
  aboutTitle: "As you work with AI,",
  aboutAccent: "your Pokémon grows.",
  aboutBody:
    "Keep using your usual AI tools. Your activity can earn XP for your Pokémon.",
  tokensTitle: "Turn token activity into XP",
  tokensBody:
    "Token activity from local Claude Code and Codex CLI session logs contributes to XP. Activity from subagents and parallel sessions is included, without counting the same records twice.",
  desktopTitle: "Desktop apps grow with your activity",
  desktopBody:
    "Claude Desktop and ChatGPT earn limited companion XP based on active and idle app states. Simply leaving an app open does not keep earning rewards.",
  privacyTitle: "PokeAIlday does not collect your prompts.",
  privacyBody:
    "Prompts, responses, source code, and raw CLI logs are not uploaded. Connecting an account syncs game state and activity credits.",
  supportTitle: "What activity counts?",
  supportLabel: "Support by tool",
  toolColumn: "Your tools",
  growthColumn: "What drives growth",
  noteColumn: "Good to know",
  cliActivity: "Local token activity",
  cliNote: "Activity in session logs contributes to XP",
  desktopActivity: "Companion activity based on active and idle app states",
  desktopNote:
    "Requires sign-in and an internet connection. Per-request tokens and whether a response was actually generated are not detected.",
  guideTitle: "Getting started",
  guideBody: "No new terminal commands to learn.",
  guideRelease:
    "Once the public release is ready, install the app on your Mac to get started.",
  releaseLink: "Check release status ↗",
  getDMG: "Get the DMG",
  getDMGBody:
    "Check the download section below for the public release status. The installer and version details will be listed when the release is ready.",
  moveApp: "Move it to Applications",
  moveAppBody:
    "Open the DMG and drag PokeAIlday into your Applications folder.",
  openApp: "Open the app and work as usual",
  openAppBody:
    "Follow the connection instructions in the app. Connect an account to sync game state. Desktop companion activity requires sign-in and an internet connection.",
  faqTitle: "Frequently asked questions",
  faqTokensQuestion: "Are tokens from Claude Desktop and ChatGPT measured too?",
  faqTokensAnswer:
    "Per-request tokens from regular conversations are not measured automatically. You can earn limited companion XP based on active and idle app states. Whether a response was actually generated is not detected.",
  faqPrivacyQuestion: "Is my code or conversation sent to a server?",
  faqPrivacyAnswer:
    "Prompts, responses, source code, and raw CLI logs are not uploaded. Connecting an account separately syncs game state and activity credits.",
  faqInstallQuestion: "Can I install it now?",
  faqInstallAnswer:
    "The public DMG download is still being prepared. Once a verified public release is ready, this page will list the download link, version, supported macOS versions, and checksum.",
  faqOfficialQuestion: "Is this an official service?",
  faqOfficialAnswer:
    "PokeAIlday is an unofficial, non-profit fan project. It generates no revenue from advertising, sales, in-app purchases, donations, or any other source. All related trademarks and copyrights belong to their respective owners.",
  downloadTitle: "Getting ready for release.",
  downloadBody: "The public macOS DMG is being prepared.",
  downloadNews: "Follow release news and development on GitHub.",
  downloadStatus: "Public download coming soon",
  githubDevelopment: "Follow development on GitHub",
  downloadNote:
    "The installer and supported versions will be listed when the public release is ready.",
  footerUnofficial: "PokeAIlday is an unofficial, non-profit fan project.",
  footerNonprofit:
    "It generates no revenue from advertising, sales, in-app purchases, donations, or any other source.",
  footerRights:
    "All related trademarks and copyrights belong to their respective owners.",
  languageLabel: "Language",
  description:
    "A macOS desktop pet that responds to and grows with your AI work",
  downloadMenu: {
    button: "Download",
    status: "Check release status",
  },
  preview: {
    title: "Meet your Pokémon",
    badge: "WEB PREVIEW",
    fieldNote: "Choose a Pokémon below.",
    pickerLabel: "Choose a Pokémon to preview",
    buttonLabel: "Preview {name}",
    caption: "An interactive web preview, not an actual app screen.",
    party: [
      {
        id: "001",
        name: "Bulbasaur",
        type: "Grass / Poison",
        text: "How about a little forest break?",
      },
      {
        id: "004",
        name: "Charmander",
        type: "Fire",
        text: "Ready to fire things up today?",
      },
      {
        id: "007",
        name: "Squirtle",
        type: "Water",
        text: "Splash some water on your face, then let’s get back to work!",
      },
      {
        id: "025",
        name: "Pikachu",
        type: "Electric",
        text: "Got a new idea? Let’s move like lightning!",
      },
      {
        id: "133",
        name: "Eevee",
        type: "Normal",
        text: "Ready to evolve today?\nI wonder what I’ll become!",
      },
      {
        id: "143",
        name: "Snorlax",
        type: "Normal",
        text: "Wake me when the build is done…",
      },
    ],
  },
};

export const messages: Record<Locale, SiteCopy> = { ko, en };
