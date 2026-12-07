export type Locale = "ko" | "en";

const ko = {
  skip: "본문으로 건너뛰기",
  home: "PokeAIlday 홈",
  mainNavigation: "주 메뉴",
  aboutLink: "서비스 소개",
  guideLink: "사용 가이드",
  heroTitle: "내 AI 작업 공간에",
  heroAccent: "포켓몬이 찾아왔다.",
  heroBody:
    "Claude Code나 Codex로 일하는 동안, 화면 한쪽에서 포켓몬이 함께해요.",
  heroCompanion: "Mac에 사는 작은 동료, PokeAIlday.",
  viewGuide: "사용 가이드 보기 →",
  desktopSupport: "AI가 작업을 시작하면 펫이 춤춰요.",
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
  routeAbout: "성장 비결 보기 ↓",
  aboutTitle: "나는 작업하고,",
  aboutAccent: "포켓몬은 레벨업!",
  aboutBody:
    "평소처럼 Claude Code나 Codex를 쓰세요. 그 작업에서 쓴 토큰이 포켓몬의 경험치가 돼요.",
  tokensTitle: "작업 한 번, 경험치 한 걸음",
  tokensBody:
    "토큰은 AI가 글이나 코드를 읽고 쓸 때 쓰는 단위예요. 앱이 Claude Code와 Codex의 작업량을 Mac에서 읽어 포켓몬 경험치로 바꿔요.",
  desktopTitle: "AI가 일하면 펫이 춤춰요",
  desktopBody:
    "Claude Code나 Codex가 작업하는 동안 펫이 움직여요. 작업이 끝나면 펫도 쉬어요.",
  privacyTitle: "PokeAIlday는 대화와 코드를 보내지 않아요",
  privacyBody:
    "AI에게 보낸 글, 답변, 코드, 도구의 원본 기록은 업로드하지 않아요. 앱 사용 여부 같은 제품 분석 이벤트는 별도로 전송해요.",
  supportTitle: "어떤 작업으로 포켓몬이 자라나요?",
  supportLabel: "도구별 지원 범위",
  toolColumn: "사용하는 도구",
  growthColumn: "경험치가 오르나요?",
  noteColumn: "알아둘 점",
  cliActivity: "네, AI가 작업할 때 올라요",
  cliNote: "Mac에 남은 토큰 사용량으로 계산해요.",
  desktopActivity: "채팅만 하면 오르지 않아요",
  desktopNote: "채팅 앱에서 주고받는 메시지는 경험치 계산에 쓰지 않아요.",
  guideTitle: "첫 동료를 만나는 세 단계",
  guideBody: "설치하고 첫 포켓몬을 골라 보세요.",
  guideRelease: "설치 파일이 공개되면 여기서 받을 수 있어요.",
  releaseLink: "배포 상태 확인 ↗",
  getDMG: "Mac 설치 파일 받기",
  getDMGBody: "설치 파일이 나오면 아래 다운로드 영역에 표시돼요.",
  moveApp: "응용 프로그램에 넣기",
  moveAppBody:
    "받은 DMG를 열고 PokeAIlday를 응용 프로그램 폴더로 끌어다 놓으세요.",
  openApp: "앱 열고 첫 포켓몬 고르기",
  openAppBody:
    "설치했나요? 이 탭에서 앱을 열면 방문과 첫 실행이 사용 통계에 연결돼요. Finder에서 바로 열어도 시작할 수 있어요.",
  openInstalledApp: "PokeAIlday 열기",
  faqTitle: "출발 전에 궁금한 점",
  faqTokensQuestion: "ChatGPT나 Claude를 웹에서 써도 포켓몬이 자라나요?",
  faqTokensAnswer:
    "Mac에서 실행한 Claude Code와 Codex의 작업만 경험치가 돼요. ChatGPT·Claude 채팅과 웹·클라우드에서 실행한 Claude Code·Codex 작업(Claude 앱의 클라우드 세션, Codex Cloud 포함)은 Mac에 기록이 남지 않아 경험치가 오르지 않아요.",
  faqPrivacyQuestion: "내 대화나 코드도 보내나요?",
  faqPrivacyAnswer:
    "PokeAIlday는 대화와 코드를 보내지 않아요. 제품 분석에는 앱을 열거나 스타터를 고른 시점 같은 사용 이벤트를 보내요.",
  faqInstallQuestion: "지금 바로 설치할 수 있나요?",
  faqInstallAnswer:
    "지금은 공개 설치 파일을 준비 중이에요. 준비되면 아래에서 받을 수 있어요.",
  faqOfficialQuestion: "공식 서비스인가요?",
  faqOfficialAnswer:
    "PokeAIlday는 비공식·비영리 팬 프로젝트예요. 광고, 유료 판매, 인앱 결제, 후원 등 어떠한 방식으로도 수익을 창출하지 않아요. 관련 상표와 저작권은 각 권리자에게 귀속됩니다.",
  downloadDmg: "macOS DMG 다운로드",
  downloadAvailableNote: "v0.3.7 · macOS 14 이상 · Apple Silicon 및 Intel",
  downloadTitle: "곧 첫 동료를 만나요",
  downloadBody: "Mac 설치 파일을 준비 중이에요.",
  downloadNews:
    "응용 프로그램 폴더에 설치한 PokeAIlday에서 업데이트를 확인할 수 있어요. v0.1.7 이하처럼 앱 안에서 업데이트 알림이 오지 않는 버전은 앱을 종료한 뒤 새 DMG의 앱으로 교체하면 돼요. 모험 데이터는 유지돼요.",
  downloadAlreadyInstalled:
    "이전 DMG나 사본에서 다른 PokeAIlday가 이미 있다고 나오면, 그 사본을 종료하고 Finder의 응용 프로그램 폴더에서 PokeAIlday를 열어 주세요.",
  downloadStatus: "공개 다운로드 준비 중",
  githubDevelopment: "GitHub에서 개발 현황 보기",
  downloadNote: "공개되면 설치 파일과 지원하는 macOS 버전을 안내할게요.",
  footerUnofficial: "PokeAIlday는 비공식·비영리 팬 프로젝트입니다.",
  footerNonprofit:
    "광고, 유료 판매, 인앱 결제, 후원 등 어떠한 방식으로도 수익을 창출하지 않습니다.",
  footerRights: "관련 상표와 저작권은 각 권리자에게 귀속됩니다.",
  languageLabel: "언어",
  seoTitle: "PokeAIlday · Claude Code·Codex와 함께 자라는 포켓몬 펫",
  description:
    "Claude Code와 Codex로 일하는 동안 화면 옆에서 춤추고 함께 자라는 macOS 포켓몬 펫. 대화와 코드는 보내지 않는 비공식 팬 프로젝트예요.",
  macOnlyNote: "macOS 전용 앱 · macOS 14 이상",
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
  heroBody:
    "Put a Pokémon on your desktop while you work in Claude Code or Codex.",
  heroCompanion: "Meet PokeAIlday, your new Mac companion.",
  viewGuide: "Read the guide →",
  desktopSupport: "When the AI gets to work, your pet dances.",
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
  routeAbout: "See how it grows ↓",
  aboutTitle: "You get to work.",
  aboutAccent: "Your Pokémon levels up.",
  aboutBody:
    "Use Claude Code or Codex as usual. The tokens those tools use during a task earn XP for your Pokémon.",
  tokensTitle: "AI work earns XP",
  tokensBody:
    "Tokens are the bits of text an AI reads and writes. PokeAIlday reads how many tokens Claude Code or Codex used on your Mac and turns that activity into XP.",
  desktopTitle: "When the AI works, your pet dances",
  desktopBody:
    "Your pet moves while Claude Code or Codex is working. When the task is done, your pet takes a break too.",
  privacyTitle: "PokeAIlday keeps your chats and code private",
  privacyBody:
    "PokeAIlday doesn’t upload your prompts, replies, code, or raw tool logs. The app separately sends product events, such as when you open it.",
  supportTitle: "What earns XP?",
  supportLabel: "Support by tool",
  toolColumn: "Your tools",
  growthColumn: "Does it earn XP?",
  noteColumn: "Good to know",
  cliActivity: "Yes, when the AI is working",
  cliNote: "XP is based on token usage recorded on your Mac.",
  desktopActivity: "Chats earn no XP",
  desktopNote: "Messages in the chat apps are left out of the XP calculation.",
  guideTitle: "Meet your first Pokémon in three steps",
  guideBody: "Install the app, then pick your starter.",
  guideRelease: "The Mac installer will be here when it’s ready.",
  releaseLink: "Check release status ↗",
  getDMG: "Download the Mac installer",
  getDMGBody: "Look below for the installer when the public release is ready.",
  moveApp: "Drop it into Applications",
  moveAppBody:
    "Open the DMG you downloaded and drag PokeAIlday into Applications.",
  openApp: "Open the app and pick your starter",
  openAppBody:
    "Installed? Open the app from this tab to link your visit and first launch in our usage stats. You can also start from Finder.",
  openInstalledApp: "Open PokeAIlday",
  faqTitle: "Before you set off",
  faqTokensQuestion:
    "Will using ChatGPT or Claude on the web help my Pokémon grow?",
  faqTokensAnswer:
    "Only Claude Code and Codex work that runs on your Mac earns XP. Chats in ChatGPT or Claude, and Claude Code or Codex tasks run on the web or in the cloud (including cloud sessions in the Claude app and Codex Cloud), leave no record on your Mac, so they don’t earn XP.",
  faqPrivacyQuestion: "Do you send my chats or code anywhere?",
  faqPrivacyAnswer:
    "PokeAIlday keeps your chats and code private. Product analytics records actions like opening the app or choosing a starter.",
  faqInstallQuestion: "Can I install it now?",
  faqInstallAnswer:
    "The public installer is on its way. You’ll find it below when it’s ready.",
  faqOfficialQuestion: "Is this an official service?",
  faqOfficialAnswer:
    "PokeAIlday is an unofficial, non-profit fan project. It generates no revenue from advertising, sales, in-app purchases, donations, or any other source. All related trademarks and copyrights belong to their respective owners.",
  downloadDmg: "Download macOS DMG",
  downloadAvailableNote: "v0.3.7 · macOS 14 or later · Apple Silicon and Intel",
  downloadTitle: "Your first Pokémon is on its way",
  downloadBody: "We’re getting the Mac installer ready.",
  downloadNews:
    "Check for updates from the PokeAIlday app in Applications. If your version doesn’t show update notices, such as v0.1.7 or earlier, quit and replace it with the app from the new DMG. Your adventure data stays on your Mac.",
  downloadAlreadyInstalled:
    "If an older DMG or copy says another PokeAIlday is already installed, quit that copy and open PokeAIlday from the Applications folder in Finder.",
  downloadStatus: "Public download coming soon",
  githubDevelopment: "Follow development on GitHub",
  downloadNote:
    "The installer and supported macOS versions will appear here at release.",
  footerUnofficial: "PokeAIlday is an unofficial, non-profit fan project.",
  footerNonprofit:
    "It generates no revenue from advertising, sales, in-app purchases, donations, or any other source.",
  footerRights:
    "All related trademarks and copyrights belong to their respective owners.",
  languageLabel: "Language",
  seoTitle: "PokeAIlday · The Pokémon pet that grows with Claude Code & Codex",
  description:
    "A Pokémon pet for macOS that dances and grows with you while you work in Claude Code or Codex. Your chats and code are never uploaded. Unofficial fan project.",
  macOnlyNote: "macOS only · macOS 14 or later",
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
