import type { Metadata } from "next";
import DownloadLink, { OpenInstalledApp, SmartDownload } from "./download-link";
import Footage, { type Clip } from "./footage";
import GuideSteps from "./guide-steps";
import { macDownloadUrl, windowsDownloadUrls } from "./landing-page";
import { messages, type Locale } from "./messages";
import { pageMetadata } from "./page-metadata";
import { homePath, SiteFooter, SiteHeader } from "./site-chrome";

type Chapter = { id: string; clip: Clip; nav: string; title: string; body: string; steps: string[]; note?: string };

// Words in [brackets] are keys. Button and menu names are the app's own words in each language.
const chapters: Record<Locale, Chapter[]> = {
  ko: [
    {
      id: "starter",
      clip: "starter",
      nav: "첫 포켓몬",
      title: "가방을 열고 첫 포켓몬 고르기",
      body: "앱을 처음 켜면 화면에 가방이 나타나요. 여기서 함께할 포켓몬을 한 마리 골라요.",
      steps: [
        "화면에 나타난 가방을 클릭해요.",
        "[←] [→]로 관동 가방이나 성도 가방을 고르고 [Enter]로 열어요. 마우스로 눌러도 돼요.",
        "몬스터볼을 골라 [Enter]를 누르면 포켓몬을 먼저 볼 수 있어요. 마음에 들면 「함께하기」를 눌러요.",
      ],
      note: "관동 가방에는 이상해씨·파이리·꼬부기, 성도 가방에는 치코리타·브케인·리아코가 있어요.",
    },
    {
      id: "pet",
      clip: "pet",
      nav: "펫",
      title: "펫을 내 화면에 맞추기",
      body: "Claude Code나 Codex로 평소처럼 일하면 경험치가 쌓여요. 펫의 크기와 움직임은 마음대로 바꿔요.",
      steps: [
        "펫을 끌어서 원하는 자리에 놓아요.",
        "펫을 우클릭하면 고정, 미니 펫, 이름, 크기를 바꾸는 메뉴가 나와요.",
        "「펫 고정」을 끄면 AI가 일하는 동안 창과 Dock 위를 돌아다녀요.",
      ],
      note: "영상은 게임 메뉴의 「펫」 화면이에요. 우클릭 메뉴와 같은 설정을 미리 보면서 바꿀 수 있어요.",
    },
    {
      id: "wild",
      clip: "encounter",
      nav: "야생 포켓몬",
      title: "야생 포켓몬과 싸우고 잡기",
      body: "AI 작업이 쌓이면 풀숲에서 야생 포켓몬이 나와요. 펫 위에 느낌표가 뜨면 만날 수 있어요.",
      steps: [
        "느낌표가 뜬 펫을 클릭하고 배틀을 시작해요.",
        "「싸운다」를 눌러 기술을 골라요. 상대의 HP가 줄수록 잡기 쉬워요.",
        "「가방」에서 몬스터볼을 골라 던져요. 파티가 가득 차면 PC 보관함으로 가요.",
      ],
    },
    {
      id: "bag",
      clip: "bag",
      nav: "가방",
      title: "가방에서 도구 쓰기",
      body: "다친 포켓몬은 상처약으로 회복해요. 가방은 메뉴에서 열거나 [⌘3]으로 바로 열어요.",
      steps: [
        "펫을 클릭해 메뉴를 열고 「가방」으로 들어가요.",
        "도구를 고르고 [Enter]를 누른 다음 「사용한다」를 골라요.",
        "회복할 포켓몬을 고르고 「예」를 누르면 HP가 차올라요.",
      ],
    },
    {
      id: "lounge",
      clip: "lounge",
      nav: "라운지",
      title: "라운지에서 쉬어 가기",
      body: "회복, 상점, PC 보관함, 친구와의 교환과 대전이 한 방에 모여 있어요. 메뉴의 「라운지」나 [⌘4]로 들어가요.",
      steps: [
        "방향키로 걷거나 가고 싶은 바닥을 클릭해요. [Shift]를 누른 채 걸으면 달려요.",
        "직원이나 PC를 클릭하면 앞까지 걸어가 말을 걸어요.",
        "간호사에게 맡기면 파티 전체가 회복돼요. 다시 맡기려면 시간이 지나거나 AI 작업이 쌓여야 해요.",
      ],
    },
    {
      id: "evolve",
      clip: "evolution",
      nav: "진화",
      title: "포켓몬 진화시키기",
      body: "진화할 때가 되면 펫 위에 ‘오잉..?’ 말풍선이 떠요.",
      steps: ["말풍선이 뜬 펫을 클릭해요.", "진화 장면이 끝날 때까지 지켜보면 새 모습이 돼요."],
    },
  ],
  en: [
    {
      id: "starter",
      clip: "starter",
      nav: "First Pokémon",
      title: "Open a case and choose your first Pokémon",
      body: "The first time you open the app, a case appears on your screen. Choose one Pokémon from it.",
      steps: [
        "Click the case on your screen.",
        "Pick the Kanto case or the Johto case with [←] [→] and open it with [Enter]. Clicking works too.",
        "Pick a Poké Ball and press [Enter] to see the Pokémon first. If you like it, press “Choose”.",
      ],
      note: "The Kanto case holds Bulbasaur, Charmander and Squirtle. The Johto case holds Chikorita, Cyndaquil and Totodile.",
    },
    {
      id: "pet",
      clip: "pet",
      nav: "Pet",
      title: "Make the pet fit your screen",
      body: "Work with Claude Code or Codex as usual and your Pokémon earns XP. Its size and movement are up to you.",
      steps: [
        "Drag the pet to where you want it.",
        "Right-click the pet to keep it in place, make it mini, show its name or change its size.",
        "Turn off “Keep Pet in Place” and it walks along your windows and the Dock while the AI works.",
      ],
      note: "The clip shows the Pet screen in the game menu. It has the same settings as the right-click menu, with a preview.",
    },
    {
      id: "wild",
      clip: "encounter",
      nav: "Wild Pokémon",
      title: "Battle and catch wild Pokémon",
      body: "As AI work adds up, wild Pokémon come out of the grass. An exclamation mark above your pet means one is here.",
      steps: [
        "Click the pet with the exclamation mark and start the battle.",
        "Press FIGHT and choose a move. The less HP the wild Pokémon has, the easier it is to catch.",
        "Open the BAG and throw a Poké Ball. If your party is full, the Pokémon goes to PC storage.",
      ],
    },
    {
      id: "bag",
      clip: "bag",
      nav: "Bag",
      title: "Use items from the Bag",
      body: "Heal a hurt Pokémon with a Potion. Open the Bag from the menu, or go straight there with [⌘3].",
      steps: [
        "Click the pet to open the menu and choose BAG.",
        "Choose an item, press [Enter], then choose USE.",
        "Choose the Pokémon to heal and answer YES. Its HP fills up.",
      ],
    },
    {
      id: "lounge",
      clip: "lounge",
      nav: "Lounge",
      title: "Take a break in the Lounge",
      body: "Healing, the shop, PC storage, and trades and battles with friends are all in one room. Choose Lounge in the menu, or press [⌘4].",
      steps: [
        "Walk with the arrow keys, or click the floor where you want to go. Hold [Shift] to run.",
        "Click a clerk or the PC to walk over and talk.",
        "The nurse heals your whole party. She needs some time, or more AI work, before she can do it again.",
      ],
    },
    {
      id: "evolve",
      clip: "evolution",
      nav: "Evolution",
      title: "Evolve your Pokémon",
      body: "When your Pokémon is ready to evolve, a speech bubble appears above it.",
      steps: ["Click the pet with the bubble.", "Watch the scene to the end and it takes its new form."],
    },
  ],
};

const text = {
  ko: {
    seoTitle: "PokeAIlday 사용 가이드 | 설치부터 배틀까지",
    description:
      "PokeAIlday를 설치하고 첫 포켓몬을 고르는 법, 펫 설정, 야생 포켓몬 배틀, 가방과 라운지 사용법을 실제 앱 화면 영상으로 알려 드려요.",
    title: "사용 가이드",
    lead: "설치부터 첫 배틀까지, 실제 앱 화면을 보면서 따라 해 보세요.",
    jump: "가이드 바로 가기",
    install: "설치하기",
    keys: "자주 쓰는 키",
    keysNote: "게임 창을 쓰고 있을 때 동작해요.",
    keyRows: [
      ["[↑] [↓] [←] [→]", "고르기, 라운지에서 걷기"],
      ["[Enter]", "결정하기"],
      ["[Esc]", "뒤로 가기, 메뉴에서는 창 닫기"],
      ["[⌘1] [⌘2] [⌘3] [⌘4]", "포켓몬, 배틀, 가방, 라운지 바로 열기"],
      ["[⌘+] [⌘−] [⌘0]", "게임 창 크게, 작게, 원래 크기로"],
      ["[?]", "앱 안에서 조작 안내 보기"],
    ],
    more: "더 알아보기",
    github: "GitHub 프로필에 펫 띄우기",
    faq: "자주 묻는 질문",
  },
  en: {
    seoTitle: "PokeAIlday guide | From install to your first battle",
    description:
      "How to install PokeAIlday, choose your first Pokémon, set up your pet, battle wild Pokémon and use the Bag and the Lounge, shown with real app screens.",
    title: "Guide",
    lead: "From install to your first battle. Follow along with the app's real screens.",
    jump: "Jump to a chapter",
    install: "Install",
    keys: "Handy keys",
    keysNote: "They work while you are using the game window.",
    keyRows: [
      ["[↑] [↓] [←] [→]", "Move the cursor, walk in the Lounge"],
      ["[Enter]", "Confirm"],
      ["[Esc]", "Go back, or close the window from the menu"],
      ["[⌘1] [⌘2] [⌘3] [⌘4]", "Open Pokémon, Battle, Bag or Lounge"],
      ["[⌘+] [⌘−] [⌘0]", "Make the game window larger, smaller or its usual size"],
      ["[?]", "See the controls inside the app"],
    ],
    more: "Learn more",
    github: "Show your pet on your GitHub profile",
    faq: "Frequently asked questions",
  },
} satisfies Record<Locale, unknown>;

/** Turns "[Enter]" into a key cap. */
const withKeys = (line: string) =>
  line.split(/(\[[^\]]+\])/).map((part, index) => (index % 2 ? <kbd key={index}>{part.slice(1, -1)}</kbd> : part));

export const guideMetadata = (locale: Locale): Metadata =>
  pageMetadata(locale, "guide/", text[locale].seoTitle, text[locale].description);

export default function Guide({ locale }: { locale: Locale }) {
  const copy = messages[locale];
  const guide = text[locale];
  const home = homePath(locale);
  const downloadUrl = macDownloadUrl();
  const windows = windowsDownloadUrls();
  return (
    <>
      <a className="skip" href="#main">
        {copy.skip}
      </a>
      <SiteHeader locale={locale} page="guide/" downloadUrl={downloadUrl} {...windows} />
      <main id="main" className="wrap guide-page">
        <div className="guide-head">
          <h1>{guide.title}</h1>
          <p>{guide.lead}</p>
          <nav aria-label={guide.jump}>
            <a href="#install">{guide.install}</a>
            {chapters[locale].map(({ id, nav }) => (
              <a key={id} href={`#${id}`}>
                {nav}
              </a>
            ))}
            <a href="#keys">{guide.keys}</a>
          </nav>
        </div>

        <section id="install" className="guide-install" aria-labelledby="install-title">
          <h2 id="install-title">{guide.install}</h2>
          <p>{downloadUrl ? copy.downloadAvailableNote : copy.guideRelease}</p>
          <GuideSteps
            steps={[
              {
                title: copy.getInstaller,
                body: downloadUrl ? undefined : copy.getInstallerBody,
                action: downloadUrl ? (
                  <DownloadLink className="button compact" href={downloadUrl} locale={locale} placement="guide">
                    {copy.downloadApp}
                  </DownloadLink>
                ) : (
                  <a className="text-link" href={`${home}#download`}>
                    {copy.releaseLink}
                  </a>
                ),
              },
              { title: copy.moveApp, body: copy.moveAppBody },
              {
                title: copy.openApp,
                body: copy.openAppBody,
                action: downloadUrl ? <OpenInstalledApp>{copy.openInstalledApp}</OpenInstalledApp> : undefined,
              },
            ]}
          />
          {(windows.windowsX64Url || windows.windowsArmUrl) && (
            <p className="guide-windows">
              {copy.windowsGuide}{" "}
              <a className="text-link" href={`${home}#download`}>
                {copy.windowsGuideLink}
              </a>
            </p>
          )}
        </section>

        {chapters[locale].map((chapter) => (
          <section className="guide-chapter" id={chapter.id} key={chapter.id} aria-labelledby={`${chapter.id}-title`}>
            <Footage clip={chapter.clip} locale={locale} />
            <div>
              <h2 id={`${chapter.id}-title`}>{chapter.title}</h2>
              <p>{withKeys(chapter.body)}</p>
              <ol>
                {chapter.steps.map((step) => (
                  <li key={step}>{withKeys(step)}</li>
                ))}
              </ol>
              {chapter.note && <p className="guide-note">{chapter.note}</p>}
            </div>
          </section>
        ))}

        <section className="guide-keys" id="keys" aria-labelledby="keys-title">
          <div>
            <h2 id="keys-title">{guide.keys}</h2>
            <p>{guide.keysNote}</p>
          </div>
          <dl>
            {guide.keyRows.map(([keys, use]) => (
              <div key={keys}>
                <dt>{withKeys(keys)}</dt>
                <dd>{use}</dd>
              </div>
            ))}
          </dl>
        </section>

        <nav className="guide-more" aria-label={guide.more}>
          <SmartDownload
            className="button"
            url={downloadUrl}
            section={`${home}#download`}
            locale={locale}
            placement="guide"
          >
            {copy.downloadPick}
          </SmartDownload>
          <a className="text-link" href={`${home}#github-pet`}>
            {guide.github}
          </a>
          <a className="text-link" href={`${home}#faq`}>
            {guide.faq}
          </a>
        </nav>
      </main>
      <SiteFooter locale={locale} />
    </>
  );
}
