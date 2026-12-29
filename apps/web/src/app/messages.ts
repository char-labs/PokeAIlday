export type Locale = "ko" | "en";
// A one-line banner above the header; null shows none. Remove it by setting null and deploying.
type SiteNotice = { id: string; text: string; link: string; href: string } | null;
const installerNoticeId = "2026-12-04-installer";

const ko = {
  skip: "본문으로 건너뛰기",
  home: "PokeAIlday 홈",
  mainNavigation: "주 메뉴",
  aboutLink: "서비스 소개",
  guideLink: "사용 가이드",
  updatesLink: "업데이트 소식",
  updatesTitle: "업데이트 소식",
  updatesAll: "바뀐 점 모두 보기",
  releasesSeoTitle: "PokeAIlday 업데이트 소식 | 버전별 바뀐 점",
  releasesDescription:
    "AI 코딩 도구와 함께 자라는 데스크톱 펫 PokeAIlday의 버전별 바뀐 점을 실제 게임 화면과 함께 봐요.",
  releasesLatest: "최신 버전",
  releasesGet: "최신 버전 받기",
  releasesJump: "버전 바로 가기",
  releasesHelp:
    "앱에서 업데이트되지 않으면 PokeAIlday를 응용 프로그램 폴더로 옮긴 뒤 다시 실행해 주세요.",
  playTitle: "일하는 동안 모험도 이어져요",
  playBody:
    "AI 작업이 쌓이면 풀숲에서 야생 포켓몬이 나와요. 모두 앱의 실제 게임 화면이에요.",
  footagePlay: "재생",
  footagePause: "멈추기",
  footage: {
    battle: "피카츄가 10만볼트로 야생 갸라도스와 싸우는 게임 화면",
    encounter: "풀숲을 지켜보던 피카츄 앞에 야생 잠만보가 나타나는 게임 화면",
    evolution: "이브이가 블래키로 진화하는 게임 화면",
    gym: "체육관 관장 유빈의 팬텀과 리자몽이 마주 서는 게임 화면",
    starter: "관동 가방과 성도 가방 중 하나를 열고 몬스터볼을 골라 첫 포켓몬을 확인하는 앱 화면",
    pet: "펫 화면에서 고정을 풀고 미니 펫과 크기를 바꾸는 앱 화면",
    bag: "메뉴에서 가방을 열고 상처약으로 피카츄를 회복하는 앱 화면",
    lounge: "라운지에서 간호사에게 걸어가 파티를 회복하는 앱 화면",
    hatch: "알에서 토게피가 태어나는 게임 화면",
  },
  noticeLabel: "알림",
  noticeClose: "알림 닫기",
  siteNotice: {
    id: installerNoticeId,
    text: "12월 4~5일에 받은 설치 파일은 첫 버전이라 스스로 업데이트되지 않아요. 다시 받아 설치하면 모험은 그대로 이어져요.",
    link: "다시 받기 ↓",
    href: "#download",
  } as SiteNotice,
  heroTitle: "AI와 코딩하면",
  heroAccent: "포켓몬이 자라요",
  heroBody:
    "AI가 코드를 작성하는 동안 내 펫은 경험치를 쌓고 진화해요.",
  heroTools: "Claude Code · Codex · Cursor 등 AI 코딩 도구",
  heroCompanion: "풀숲에서 야생 포켓몬을 만나면 배틀하고 잡을 수도 있어요.",
  getFree: "무료 다운로드",
  seePlay: "실제 플레이 보기 ↓",
  seeProfile: "GitHub 프로필에 내 펫 올리기 →",
  viewGuide: "사용 가이드 보기 →",
  pokeBall: "몬스터볼",
  greatBall: "슈퍼볼",
  ultraBall: "하이퍼볼",
  potion: "상처약",
  superPotion: "좋은상처약",
  fullHeal: "만병통치제",
  aboutTitle: "나는 작업하고,",
  aboutAccent: "포켓몬은 레벨업!",
  aboutBody:
    "평소처럼 AI 코딩 도구를 쓰세요. 그 작업에서 쓴 토큰이 포켓몬의 경험치가 돼요.",
  tokensTitle: "작업 한 번, 경험치 한 걸음",
  tokensBody:
    "토큰은 AI가 글이나 코드를 읽고 쓸 때 쓰는 단위예요. 앱이 AI 코딩 도구의 작업량을 컴퓨터에서 읽어 포켓몬 경험치로 바꿔요.",
  desktopTitle: "AI가 일하면 펫이 뛰어다녀요",
  desktopBody:
    "AI 코딩 도구가 작업하는 동안 펫이 움직여요. 작업이 끝나면 펫도 쉬어요.",
  privacyTitle: "PokeAIlday는 대화와 코드를 보내지 않아요",
  privacyBody:
    "AI에게 보낸 글, 답변, 코드, 도구의 원본 기록은 업로드하지 않아요. 앱 실행, 웹 방문과 다운로드 클릭은 집계해요. 어디서 왔는지는 GitHub, 검색, 기타, 직접 방문·알 수 없음으로만 구분해요.",
  supportTitle: "어떤 작업으로 포켓몬이 자라나요?",
  supportLabel: "도구별 지원 범위",
  toolColumn: "사용하는 도구",
  growthColumn: "경험치가 오르나요?",
  noteColumn: "알아둘 점",
  cliActivity: "네, AI가 작업할 때 올라요",
  cliNote: "컴퓨터에 남은 토큰 사용량으로 계산해요.",
  otherToolsNote:
    "컴퓨터에 남은 기록으로 계산해요. Cursor는 에디터에서 한 작업만 세고, 토큰 수가 없으면 답변 길이로 추정해요.",
  appActivity: "네, 작업 기록이 남으면 올라요",
  appNote: "Claude Desktop의 Code·Work 세션과 Codex Desktop 채팅은 이 컴퓨터에 남은 사용량으로 계산해요.",
  chatTools: "ChatGPT · Claude 채팅",
  desktopActivity: "채팅만 하면 오르지 않아요",
  desktopNote: "경험치는 오르지 않지만 앱을 앞에 두고 쓰는 시간만큼 야생 포켓몬이 가까워져요.",
  guideRelease: "설치 파일이 공개되면 여기서 받을 수 있어요.",
  releaseLink: "배포 상태 확인 ↗",
  getInstaller: "설치 파일 받기",
  getInstallerBody: "설치 파일이 나오면 아래 다운로드 영역에 표시돼요.",
  moveApp: "응용 프로그램에 넣기",
  moveAppBody:
    "받은 파일을 열고 PokeAIlday를 응용 프로그램 폴더로 끌어다 놓으세요.",
  openApp: "앱 열고 첫 포켓몬 고르기",
  openAppBody:
    "설치했나요? 이 탭에서 앱을 열면 방문과 첫 실행이 사용 통계에 연결돼요. Finder에서 바로 열어도 시작할 수 있어요.",
  openInstalledApp: "PokeAIlday 열기",
  githubPetTitle: "GitHub 프로필에 내 펫을 띄워요",
  githubPetBody:
    "대표 펫이 프로필 README에서 걷고 뛰고 춤춰요. 한 번만 연결하면 돼요.",
  githubPetPath: "내아이디 / README.md",
  githubPetPreviewLabel: "GitHub 프로필 README에서 피카츄가 걷다가 뛰고 춤추는 미리보기",
  githubPetSteps: [
    {
      title: "펫 메뉴에서 연결",
      body: "펫을 우클릭해 「GitHub 프로필에 펫 올리기」를 열고 「GitHub 연결」을 눌러요.",
    },
    {
      title: "코드 붙여 넣기",
      body: "GitHub 화면이 열리면 8자리 코드를 붙여 넣고 Authorize를 눌러요. 코드는 앱이 미리 복사해 둬요.",
    },
    {
      title: "저장소 고르기",
      body: "내 프로필 저장소(아이디/아이디)를 고르고 Install을 눌러요. 처음 연결할 때만 하면 돼요.",
    },
  ],
  githubPetAuto:
    "대표 펫을 바꾸거나 레벨이 오르면 몇 분 안에 프로필 그림도 바뀌어요.",
  githubPetAdjustTitle: "크기와 위치 바꾸기",
  githubPetAdjustApp:
    "앱의 「GitHub 프로필에 펫 올리기」 화면에서 그림 크기를 고를 수 있어요. 「미니 펫」을 켜면 미니 펫 모습으로 올라가요.",
  githubPetAdjustReadme:
    "프로필에서 보이는 위치와 폭은 프로필 저장소의 README.md에서 바꿔요. align과 width 값만 고치면 되고, 펫 그림이 새로 올라가도 고친 값은 그대로예요.",
  githubPetCodeAlt: "PokeAIlday에서 키우는 내 대표 펫",
  githubPetAdjustNotes: [
    { code: "align", body: "left는 왼쪽, center는 가운데, right는 오른쪽이에요." },
    { code: "width", body: "그림 폭(px)이에요. 높이는 저절로 맞춰져요. 앱에서 크기를 바꿨다면 이 값도 보통은 640, 작게는 320으로 고쳐 주세요." },
    { code: "<!-- pokeailday-pet:… -->", body: "이런 줄은 지우지 마세요. 앱이 펫 위치를 찾을 때 써요." },
  ],
  githubPetPrivacy:
    "프로필에는 펫 그림, 이름, 레벨만 올라가요. 대화나 코드, 토큰 기록은 올리지 않아요.",
  faqTitle: "출발 전에 궁금한 점",
  faqTokensQuestion: "ChatGPT나 Claude를 웹에서 써도 포켓몬이 자라나요?",
  faqTokensAnswer:
    "내 컴퓨터에서 Claude Code, Codex, Cursor 같은 AI 코딩 도구로 한 작업, 그리고 컴퓨터에 기록이 남는 Claude Desktop의 Code·Work 세션과 Codex Desktop 채팅이 경험치가 돼요. ChatGPT·Claude 채팅과 웹·클라우드에서 실행한 작업(Claude 앱의 클라우드 세션, Codex Cloud 포함)은 컴퓨터에 기록이 남지 않아 경험치가 오르지 않아요.",
  faqPrivacyQuestion: "내 대화나 코드 내용이 서버에 전송되나요?",
  faqPrivacyAnswer:
    "PokeAIlday는 대화와 코드 내용을 서버에 보내지 않아요. 내 컴퓨터에서 돌아가는 로컬 기반 데스크톱 앱이고, 더 나은 업데이트를 위해 앱을 열거나 첫 포켓몬을 고른 시점 같은 분석 이벤트만 보내요.",
  faqInstallQuestion: "지금 바로 설치할 수 있나요?",
  faqInstallAnswer:
    "지금은 공개 설치 파일을 준비 중이에요. 준비되면 아래에서 받을 수 있어요.",
  faqOfficialQuestion: "공식 서비스인가요?",
  faqOfficialAnswer:
    "PokeAIlday는 비공식·비영리 팬 프로젝트예요. 광고, 유료 판매, 인앱 결제, 후원 등 어떤 방식으로도 수익을 내지 않아요. 관련 상표와 저작권은 각 권리자에게 있어요.",
  downloadApp: "macOS 앱 다운로드",
  downloadAvailableNote: "v1.0.0 · macOS 14 이상 · Apple Silicon 및 Intel",
  downloadBody: "Mac 설치 파일을 준비 중이에요.",
  downloadNews:
    "응용 프로그램 폴더에 설치한 PokeAIlday에서 업데이트를 확인할 수 있어요. v0.1.7 이하처럼 앱 안에서 업데이트 알림이 오지 않는 버전은 앱을 종료한 뒤 새로 받은 앱으로 바꾸면 돼요. 모험 데이터는 유지돼요.",
  downloadAlreadyInstalled:
    "이전에 받은 설치 파일이나 사본에서 다른 PokeAIlday가 이미 있다고 나오면, 그 사본을 종료하고 Finder의 응용 프로그램 폴더에서 PokeAIlday를 열어 주세요.",
  downloadStatus: "공개 다운로드 준비 중",
  footerUnofficial: "PokeAIlday는 비공식·비영리 팬 프로젝트예요.",
  footerNonprofit:
    "광고, 유료 판매, 인앱 결제, 후원 등 어떤 방식으로도 수익을 내지 않아요.",
  footerRights: "관련 상표와 저작권은 각 권리자에게 있어요.",
  languageLabel: "언어",
  themeLabel: "밤 모드",
  downloadPick: "PokeAIlday 받기",
  macPlatform: "macOS",
  macAction: "앱 다운로드",
  macActionFor: "{chip}용 앱 다운로드",
  windowsPlatform: "Windows",
  windowsStatus: "준비 중",
  windowsAction: "시험판 다운로드",
  windowsAvailableNote: "Windows 시험판 · Windows 10·11 · x64 및 ARM64",
  windowsInstall:
    "Windows에서는 내려받은 exe 파일을 바로 실행하세요. 아직 코드 서명이 없어서 ‘Windows의 PC 보호’ 화면이 뜨면 추가 정보 → 실행을 누르세요. S 모드 PC에서는 실행되지 않아요. ARM PC라면 ARM64 파일을 받으세요.",
  windowsGuide: "Windows를 쓰나요? 설치 방법이 조금 달라요.",
  windowsGuideLink: "Windows 설치 방법 보기 →",
  notFoundTitle: "찾는 페이지가 없어요",
  notFoundBody: "주소가 바뀌었거나 없는 페이지예요. 홈에서 다시 시작해 주세요.",
  notFoundHome: "홈으로 가기",
  notFoundDialog: "잠만보가 길을 막고 자고 있다…",
  windowsNote: "Windows 버전을 만들고 있어요. 나오면 여기서 받을 수 있어요.",
  seoTitle: "PokeAIlday · Claude Code·Codex와 함께 자라는 포켓몬 펫",
  description:
    "Claude Code, Codex, Cursor 같은 AI 코딩 도구로 일하는 동안 화면 옆에서 뛰어다니고 함께 자라는 데스크톱 포켓몬 펫. macOS에서 쓸 수 있고 Windows는 시험판이에요. 대화와 코드는 보내지 않는 비공식 팬 프로젝트예요.",
  platformNote: "macOS · Windows 시험판",
  downloadMenu: {
    button: "다운로드",
    pick: "컴퓨터에 맞는 버전을 골라 주세요.",
    device: {
      mac: {
        arm: "Apple Silicon Mac이에요.",
        x86: "Intel Mac이에요.",
        unknown: "Mac이에요. 칩과 상관없이 같은 파일이에요.",
      },
      windows: {
        arm: "ARM 칩을 쓰는 Windows PC예요.",
        x86: "x64 칩을 쓰는 Windows PC예요.",
        unknown: "Windows PC예요. 칩에 맞는 버전을 골라 주세요.",
      },
    },
    thisDevice: "이 컴퓨터",
    soon: "준비 중",
    mac: "macOS",
    macNote: "Apple Silicon, Intel 공용",
    windowsX64: "Windows x64",
    windowsX64Note: "Intel, AMD 칩, 시험판",
    windowsArm: "Windows ARM64",
    windowsArmNote: "Snapdragon 같은 ARM 칩, 시험판",
  },
  preview: {
    title: "포켓몬을 만나보세요",
    badge: "웹 미리보기",
    fieldNote: "아래에서 포켓몬을 골라보세요.",
    pickerLabel: "미리 볼 포켓몬 선택",
    buttonLabel: "{name} 미리보기",
    menu: {
      hint: "펫을 우클릭해 보세요",
      label: "펫 메뉴",
      items: [
        { label: "펫 고정", checked: true, text: "앱에서 펫은 처음에 그 자리에 고정돼 있어요. 고정을 풀면 화면 바닥으로 내려와 AI가 일할 때 돌아다녀요." },
        { label: "미니 펫", checked: false, text: "펫을 작은 파티 아이콘으로 바꿔요. 다시 누르면 원래 크기로 돌아와요." },
        { label: "이름 표시", checked: true, text: "펫 발밑에 포켓몬 이름을 보여 주거나 숨겨요." },
        { label: "경험치 표시", checked: true, text: "펫 발밑의 경험치 바를 보여 주거나 숨겨요. AI 작업으로 경험치가 오르면 바가 차올라요." },
        { label: "크게 (⌘+)", text: "펫을 크게 키워요. 게임 창이 열려 있을 때는 ⌘+로도 돼요." },
        { label: "작게 (⌘−)", text: "펫을 작게 줄여요. 게임 창이 열려 있을 때는 ⌘−로도 돼요." },
      ] as { label: string; checked?: boolean; text: string }[],
    },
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
  updatesLink: "Updates",
  updatesTitle: "Updates",
  updatesAll: "See every change",
  releasesSeoTitle: "PokeAIlday updates | What changed in each version",
  releasesDescription:
    "What changed in each version of PokeAIlday, the desktop pet that grows with your AI coding tools, shown with real game screens.",
  releasesLatest: "Latest version",
  releasesGet: "Get the latest version",
  releasesJump: "Jump to a version",
  releasesHelp:
    "If the app does not update, move PokeAIlday to your Applications folder and open it again.",
  playTitle: "Your adventure goes on while you work",
  playBody:
    "As AI work adds up, wild Pokémon come out of the grass. These are the app's real game screens.",
  footagePlay: "Play",
  footagePause: "Pause",
  footage: {
    battle: "Game screen: Pikachu battles a wild Gyarados with Thunderbolt",
    encounter: "Game screen: a wild Snorlax appears before Pikachu, who was watching the grass",
    evolution: "Game screen: Eevee evolves into Umbreon",
    gym: "Game screen: Gym Leader Morty's Gengar faces Charizard",
    starter: "App screen: opening the Kanto case and choosing a Poké Ball to see the first Pokémon",
    pet: "App screen: letting the pet walk, making it mini and changing its size on the Pet page",
    bag: "App screen: opening the Bag from the menu and healing Pikachu with a Potion",
    lounge: "App screen: walking to the nurse in the Lounge, who heals the party",
    hatch: "Game screen: Togepi hatches from an Egg",
  },
  noticeLabel: "Notice",
  noticeClose: "Dismiss notice",
  siteNotice: {
    id: installerNoticeId,
    text: "The installer downloaded on Dec 4–5 is the first version, which can't update itself. Install it again and your adventure carries over.",
    link: "Download again ↓",
    href: "#download",
  },
  heroTitle: "Code with AI.",
  heroAccent: "Raise Pokémon.",
  heroBody:
    "Your desktop pet earns XP and evolves as you code with AI.",
  heroTools: "Claude Code · Codex · Cursor and more",
  heroCompanion: "Battle and catch wild Pokémon along the way.",
  getFree: "Download free",
  seePlay: "Watch gameplay ↓",
  seeProfile: "Show your pet on GitHub →",
  viewGuide: "Read the guide →",
  pokeBall: "Poké Ball",
  greatBall: "Great Ball",
  ultraBall: "Ultra Ball",
  potion: "Potion",
  superPotion: "Super Potion",
  fullHeal: "Full Heal",
  aboutTitle: "You get to work.",
  aboutAccent: "Your Pokémon levels up.",
  aboutBody:
    "Use your AI coding tools as usual. The tokens those tools use during a task earn XP for your Pokémon.",
  tokensTitle: "AI work earns XP",
  tokensBody:
    "Tokens are the bits of text an AI reads and writes. PokeAIlday reads how much your AI coding tools worked on your computer and turns that activity into XP.",
  desktopTitle: "When the AI works, your pet runs around",
  desktopBody:
    "Your pet moves while your AI coding tools are working. When the task is done, your pet takes a break too.",
  privacyTitle: "PokeAIlday keeps your chats and code private",
  privacyBody:
    "PokeAIlday doesn’t upload your prompts, replies, code, or raw tool logs. We count app launches, website visits and download clicks. We group referrals as GitHub, search, other, or direct/unknown.",
  supportTitle: "What earns XP?",
  supportLabel: "Support by tool",
  toolColumn: "Your tools",
  growthColumn: "Does it earn XP?",
  noteColumn: "Good to know",
  cliActivity: "Yes, when the AI is working",
  cliNote: "XP is based on token usage recorded on your computer.",
  otherToolsNote:
    "XP is based on records on your computer. Cursor counts work in the editor only, estimated from the length of its answers when it leaves no token count.",
  appActivity: "Yes, when the session leaves a record",
  appNote: "Code and Work sessions in Claude Desktop and Codex Desktop chats count from the usage they leave on your computer.",
  chatTools: "ChatGPT · Claude chats",
  desktopActivity: "Chats earn no XP",
  desktopNote: "They earn no XP, but time with the app in front brings the next wild Pokémon closer.",
  guideRelease: "The Mac installer will be here when it’s ready.",
  releaseLink: "Check release status ↗",
  getInstaller: "Download the installer",
  getInstallerBody: "Look below for the installer when the public release is ready.",
  moveApp: "Drop it into Applications",
  moveAppBody:
    "Open the file you downloaded and drag PokeAIlday into Applications.",
  openApp: "Open the app and pick your starter",
  openAppBody:
    "Installed? Open the app from this tab to link your visit and first launch in our usage stats. You can also start from Finder.",
  openInstalledApp: "Open PokeAIlday",
  githubPetTitle: "Your pet lives on your GitHub profile too",
  githubPetBody:
    "Your lead Pokémon walks, hops and dances in your profile README. Connect once and the app keeps it up to date.",
  githubPetPath: "your-id / README.md",
  githubPetPreviewLabel: "Preview: Pikachu walks, hops and dances in a GitHub profile README",
  githubPetSteps: [
    {
      title: "Connect from the pet menu",
      body: "Right-click your pet, open “Show my pet on GitHub” and choose “Connect GitHub”.",
    },
    {
      title: "Paste the code",
      body: "The 8-character code is already copied. Paste it on the GitHub page and press Authorize.",
    },
    {
      title: "Pick your repository",
      body: "Only the first time. Choose your profile repository (your-id/your-id) and press Install.",
    },
  ],
  githubPetAuto:
    "After that there is nothing to do. When your lead Pokémon changes or levels up, your profile picture updates within a few minutes.",
  githubPetAdjustTitle: "Change the size and position",
  githubPetAdjustApp:
    "In the app, open “Show my pet on GitHub” to pick the Normal or Small size, or turn on “Mini Pet”.",
  githubPetAdjustReadme:
    "For the position and width, edit only the align and width values in your profile repository's README.md. They stay as you set them when the pet's picture changes.",
  githubPetCodeAlt: "My PokeAIlday pet",
  githubPetAdjustNotes: [
    { code: "align", body: "Use left, center or right." },
    { code: "width", body: "The picture's width in pixels; the height follows. If you change the size in the app, set this to 640 for Normal or 320 for Small." },
    { code: "<!-- pokeailday-pet:… -->", body: "Keep the lines that look like this. The app uses them to find your pet's place." },
  ],
  githubPetPrivacy:
    "Only the pet's picture, name and level go up. Your conversations, code and token history stay on your computer.",
  faqTitle: "Before you set off",
  faqTokensQuestion:
    "Will using ChatGPT or Claude on the web help my Pokémon grow?",
  faqTokensAnswer:
    "Work you do on your computer with AI coding tools like Claude Code, Codex and Cursor earns XP, and so do Claude Desktop Code and Work sessions and Codex Desktop chats that leave a record on your computer. Chats in ChatGPT or Claude, and tasks run on the web or in the cloud (including cloud sessions in the Claude app and Codex Cloud), leave no record on your computer, so they don’t earn XP.",
  faqPrivacyQuestion: "Are my conversations or code sent to a server?",
  faqPrivacyAnswer:
    "PokeAIlday does not send your conversations or code to a server. It is a desktop app that runs locally on your computer, and it only sends analytics events, such as opening the app or choosing a starter, to help improve updates.",
  faqInstallQuestion: "Can I install it now?",
  faqInstallAnswer:
    "The public installer is on its way. You’ll find it below when it’s ready.",
  faqOfficialQuestion: "Is this an official service?",
  faqOfficialAnswer:
    "PokeAIlday is an unofficial, non-profit fan project. It generates no revenue from advertising, sales, in-app purchases, donations, or any other source. All related trademarks and copyrights belong to their respective owners.",
  downloadApp: "Download the macOS app",
  downloadAvailableNote: "v1.0.0 · macOS 14 or later · Apple Silicon and Intel",
  downloadBody: "We’re getting the Mac installer ready.",
  downloadNews:
    "Check for updates from the PokeAIlday app in Applications. If your version doesn’t show update notices, such as v0.1.7 or earlier, quit and replace it with the newly downloaded app. Your adventure data stays on your Mac.",
  downloadAlreadyInstalled:
    "If an older installer or copy says another PokeAIlday is already installed, quit that copy and open PokeAIlday from the Applications folder in Finder.",
  downloadStatus: "Public download coming soon",
  footerUnofficial: "PokeAIlday is an unofficial, non-profit fan project.",
  footerNonprofit:
    "It generates no revenue from advertising, sales, in-app purchases, donations, or any other source.",
  footerRights:
    "All related trademarks and copyrights belong to their respective owners.",
  languageLabel: "Language",
  themeLabel: "Night mode",
  downloadPick: "Get PokeAIlday",
  macPlatform: "macOS",
  macAction: "Download the app",
  macActionFor: "Download for {chip}",
  windowsPlatform: "Windows",
  windowsStatus: "In development",
  windowsAction: "Download beta",
  windowsAvailableNote: "Windows beta · Windows 10 and 11 · x64 and ARM64",
  windowsInstall:
    "On Windows, open the downloaded .exe file to start playing. The beta isn’t code-signed yet, so if “Windows protected your PC” appears, choose More info → Run anyway. It doesn’t run on PCs in S mode. On an ARM PC, get the ARM64 file.",
  windowsGuide: "On Windows? Setup is a little different.",
  windowsGuideLink: "See the Windows steps →",
  notFoundTitle: "Page not found",
  notFoundBody: "This address moved or never existed. Start again from the home page.",
  notFoundHome: "Go to the home page",
  notFoundDialog: "Snorlax is asleep, blocking the path…",
  windowsNote: "We're building the Windows version. It will be available here.",
  seoTitle: "PokeAIlday · The Pokémon pet that grows with Claude Code & Codex",
  description:
    "A desktop Pokémon pet that runs around and grows with you while you work with AI coding tools like Claude Code, Codex and Cursor. Available on macOS, with a Windows beta. Your chats and code are never uploaded. Unofficial fan project.",
  platformNote: "macOS · Windows beta",
  downloadMenu: {
    button: "Download",
    pick: "Choose the version for your computer.",
    device: {
      mac: {
        arm: "You're on an Apple Silicon Mac.",
        x86: "You're on an Intel Mac.",
        unknown: "You're on a Mac. Every chip uses the same file.",
      },
      windows: {
        arm: "You're on a Windows PC with an ARM chip.",
        x86: "You're on a Windows PC with an x64 chip.",
        unknown: "You're on a Windows PC. Choose the version for your chip.",
      },
    },
    thisDevice: "This computer",
    soon: "in development",
    mac: "macOS",
    macNote: "Apple Silicon and Intel",
    windowsX64: "Windows x64",
    windowsX64Note: "Intel and AMD chips, beta",
    windowsArm: "Windows ARM64",
    windowsArmNote: "ARM chips such as Snapdragon, beta",
  },
  preview: {
    title: "Meet your Pokémon",
    badge: "WEB PREVIEW",
    fieldNote: "Choose a Pokémon below.",
    pickerLabel: "Choose a Pokémon to preview",
    buttonLabel: "Preview {name}",
    menu: {
      hint: "Right-click your pet",
      label: "Pet menu",
      items: [
        { label: "Keep Pet in Place", checked: true, text: "In the app your pet starts out in place. Turn this off and it drops to the bottom of the screen and walks around while your AI works." },
        { label: "Mini Pet", checked: false, text: "Shows your pet as a small party icon. Choose it again to return to full size." },
        { label: "Show Name", checked: true, text: "Shows or hides the Pokémon's name under your pet." },
        { label: "Show EXP", checked: true, text: "Shows or hides the EXP bar under your pet. It fills up as your AI work earns EXP." },
        { label: "Larger (⌘+)", text: "Makes your pet bigger. While the game panel is open, ⌘+ works too." },
        { label: "Smaller (⌘−)", text: "Makes your pet smaller. While the game panel is open, ⌘− works too." },
      ],
    },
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
