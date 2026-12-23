import { messages, type Locale } from "./messages";
import LanguageSwitcher from "./language-switcher";
import DownloadLink, { OpenInstalledApp, WebPageVisit } from "./download-link";
import PartyPreview from "./party-preview";
import ThemeSwitch from "./theme-switch";
import GuideSteps from "./guide-steps";
import GitHubPetPreview from "./github-pet-preview";
import { ExpCutscene, LevelCutscene, WorkCutscene } from "./cutscenes";
import PlayWhenVisible from "./play-when-visible";
import UpdateNews from "./update-news";
import SiteNotice from "./site-notice";
import { siteUrl } from "./site";
const repository = "https://github.com/char-labs/pokeAIlday";
const releaseDmgUrl =
  "https://github.com/char-labs/PokeAIlday-downloads/releases/download/v0.4.5/pokeAIlday.dmg";
// Empty until the Windows build ships; set it (or POKEAILDAY_WINDOWS_URL) to turn the in-development slot into a download.
const releaseWindowsUrl = "";
const githubReleaseAsset =
  /^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/releases\/(?:download\/[\w.+%-]+|latest\/download)\/[\w.+%-]+\.(dmg|exe|msi|zip)$/;

// Only a GitHub release asset of the expected type is linked; anything else falls back to the placeholder.
function releaseUrl(
  configured: string | undefined,
  fallback: string,
  extensions: string[],
) {
  const url = (configured ?? fallback).trim();
  const extension = githubReleaseAsset.exec(url)?.[1];
  return extension && extensions.includes(extension) ? url : undefined;
}

function Mark() {
  return <img src="/sprites/poke-ball.png" width="32" height="32" alt="" />;
}

type SiteCopy = (typeof messages)[Locale];

// macOS downloads now; Windows is shown as in development so the page never reads as Mac-only.
function Platforms({
  copy,
  downloadUrl,
  windowsUrl,
  locale,
  placement,
}: {
  copy: SiteCopy;
  downloadUrl: string | undefined;
  windowsUrl: string | undefined;
  locale: Locale;
  placement: "hero" | "download_section";
}) {
  const mac = (
    <>
      <strong>{copy.macPlatform}</strong>
      <span>{downloadUrl ? copy.macAction : copy.downloadStatus}</span>
    </>
  );
  return (
    <div className="platforms">
      {placement === "hero" && (
        <p className="platforms-title">{copy.downloadPick}</p>
      )}
      <div className="platform-list">
        {downloadUrl ? (
          <DownloadLink
            className="platform is-ready"
            href={downloadUrl}
            locale={locale}
            placement={placement}
          >
            {mac}
          </DownloadLink>
        ) : (
          <a className="platform is-ready" href={repository}>
            {mac}
          </a>
        )}
        {windowsUrl ? (
          <DownloadLink
            className="platform is-ready"
            href={windowsUrl}
            locale={locale}
            placement={placement}
            platform="windows"
          >
            <strong>{copy.windowsPlatform}</strong>
            <span>{copy.windowsAction}</span>
          </DownloadLink>
        ) : (
          <div className="platform is-soon">
            <strong>{copy.windowsPlatform}</strong>
            <span>{copy.windowsStatus}</span>
          </div>
        )}
      </div>
    </div>
  );
}

export default function LandingPage({ locale }: { locale: Locale }) {
  const copy = messages[locale];
  const downloadUrl = releaseUrl(
    process.env.POKEAILDAY_DMG_URL,
    releaseDmgUrl,
    ["dmg"],
  );
  const windowsUrl = releaseUrl(
    process.env.POKEAILDAY_WINDOWS_URL,
    releaseWindowsUrl,
    ["exe", "msi", "zip"],
  );
  const home = locale === "ko" ? "/" : "/en/";
  const structuredData = {
    "@context": "https://schema.org",
    "@type": "SoftwareApplication",
    name: "PokeAIlday",
    description: copy.description,
    url: `${siteUrl}${home}`,
    image: `${siteUrl}${home}og-image.png`,
    inLanguage: locale,
    applicationCategory: "EntertainmentApplication",
    operatingSystem: windowsUrl ? "macOS 14 or later, Windows" : "macOS 14 or later",
    offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
    ...(downloadUrl && { downloadUrl }),
  };
  return (
    <>
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{
          __html: JSON.stringify(structuredData).replace(/</g, "\\u003c"),
        }}
      />
      <WebPageVisit locale={locale} />
      <a className="skip" href="#main">
        {copy.skip}
      </a>
      {copy.siteNotice && (
        <SiteNotice
          id={copy.siteNotice.id}
          closeLabel={copy.noticeClose}
        >
          <strong>{copy.noticeLabel}</strong>
          <span>{copy.siteNotice.text}</span>
          <a href={copy.siteNotice.href}>{copy.siteNotice.link}</a>
        </SiteNotice>
      )}
      <header className="site-header wrap">
        <a className="brand" href={home} aria-label={copy.home}>
          <Mark />
          <span>PokeAIlday</span>
        </a>
        <nav aria-label={copy.mainNavigation}>
          <a href="#about">{copy.aboutLink}</a>
          <a href="#guide">{copy.guideLink}</a>
          <a href="#updates">{copy.updatesLink}</a>
          <a href="#faq">FAQ</a>
        </nav>
        <div className="header-actions">
          <ThemeSwitch label={copy.themeLabel} />
          <LanguageSwitcher locale={locale} label={copy.languageLabel} />
          <a className="button compact header-download" href="#download">
            {copy.downloadMenu.button}
          </a>
        </div>
      </header>
      <main id="main">
        <div className="stage">
        <section className="hero wrap" aria-labelledby="hero-title">
          <div className="hero-copy">
            <h1 id="hero-title">
              {copy.heroTitle}
              <br />
              <span>{copy.heroAccent}</span>
            </h1>
            <p>
              {copy.heroBody}
              <br />
              {copy.heroCompanion}
            </p>
            <div className="hero-actions">
              <a className="text-link" href="#guide">
                {copy.viewGuide}
              </a>
            </div>
            <p className="hero-note">
              Claude Code · Codex
              <br />
              {copy.desktopSupport}
            </p>
            <div className="inventory" aria-label={copy.inventoryLabel}>
              <span>{copy.inventoryTitle}</span>
              {[
                "poke-ball",
                "great-ball",
                "ultra-ball",
                "potion",
                "super-potion",
                "full-heal",
              ].map((name, i) => (
                <img
                  key={name}
                  src={`/sprites/${name}.png`}
                  width="48"
                  height="48"
                  alt={
                    [
                      copy.pokeBall,
                      copy.greatBall,
                      copy.ultraBall,
                      copy.potion,
                      copy.superPotion,
                      copy.fullHeal,
                    ][i]
                  }
                />
              ))}
            </div>
          </div>
          <div className="hero-device">
            <PartyPreview labels={copy.preview}>
              <Platforms
                copy={copy}
                downloadUrl={downloadUrl}
                windowsUrl={windowsUrl}
                locale={locale}
                placement="hero"
              />
            </PartyPreview>
            {downloadUrl && (
              <p className="device-note">{copy.downloadAvailableNote}</p>
            )}
          </div>
        </section>
        </div>

        <section className="section wrap about" id="about">
          <div className="section-head">
            <h2>
              {copy.aboutTitle}
              <br />
              {copy.aboutAccent}
            </h2>
            <p>{copy.aboutBody}</p>
          </div>
          <PlayWhenVisible className="route">
            <li>
              <div className="scene"><WorkCutscene /></div>
              <span>{copy.routeWork}</span>
            </li>
            <li>
              <div className="scene"><ExpCutscene /></div>
              <span>{copy.routeXP}</span>
            </li>
            <li>
              <div className="scene"><LevelCutscene /></div>
              <span>{copy.routeLevel}</span>
            </li>
          </PlayWhenVisible>
          <div className="editorial">
            <article>
              <h3>
                <img
                  className="section-item"
                  src="/sprites/great-ball.png"
                  width="40"
                  height="40"
                  alt=""
                />
                {copy.tokensTitle}
              </h3>
              <p>{copy.tokensBody}</p>
            </article>
            <article>
              <h3>
                <img
                  className="section-item"
                  src="/sprites/potion.png"
                  width="40"
                  height="40"
                  alt=""
                />
                {copy.desktopTitle}
              </h3>
              <p>{copy.desktopBody}</p>
            </article>
            <article>
              <h3>
                <img
                  className="section-item"
                  src="/sprites/full-heal.png"
                  width="40"
                  height="40"
                  alt=""
                />
                {copy.privacyTitle}
              </h3>
              <p>{copy.privacyBody}</p>
            </article>
          </div>
        </section>

        <section className="support section wrap" id="support">
          <h2>{copy.supportTitle}</h2>
          <div
            className="support-table"
            role="region"
            aria-label={copy.supportLabel}
            tabIndex={0}
          >
            <table>
              <thead>
                <tr>
                  <th scope="col">{copy.toolColumn}</th>
                  <th scope="col">{copy.growthColumn}</th>
                  <th scope="col">{copy.noteColumn}</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <th scope="row">Claude Code · Codex</th>
                  <td data-label={copy.growthColumn}>{copy.cliActivity}</td>
                  <td data-label={copy.noteColumn}>{copy.cliNote}</td>
                </tr>
                <tr>
                  <th scope="row">Claude Desktop · Codex Desktop</th>
                  <td data-label={copy.growthColumn}>{copy.appActivity}</td>
                  <td data-label={copy.noteColumn}>{copy.appNote}</td>
                </tr>
                <tr>
                  <th scope="row">{copy.chatTools}</th>
                  <td data-label={copy.growthColumn}>{copy.desktopActivity}</td>
                  <td data-label={copy.noteColumn}>{copy.desktopNote}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section className="section wrap guide" id="guide">
          <div className="section-head">
            <h2>{copy.guideTitle}</h2>
            <p>
              {copy.guideBody}
              <br />
              {downloadUrl ? copy.downloadAvailableNote : copy.guideRelease}
            </p>
          </div>
          <GuideSteps
            steps={[
              {
                title: copy.getDMG,
                body: downloadUrl ? undefined : copy.getDMGBody,
                action: downloadUrl ? (
                  <DownloadLink
                    className="button compact"
                    href={downloadUrl}
                    locale={locale}
                    placement="guide"
                  >
                    {copy.downloadDmg}
                  </DownloadLink>
                ) : (
                  <a className="text-link" href="#download">
                    {copy.releaseLink}
                  </a>
                ),
              },
              { title: copy.moveApp, body: copy.moveAppBody },
              {
                title: copy.openApp,
                body: copy.openAppBody,
                action: downloadUrl ? (
                  <OpenInstalledApp>{copy.openInstalledApp}</OpenInstalledApp>
                ) : undefined,
              },
            ]}
          />
        </section>

        <section className="section wrap github-pet" id="github-pet" aria-labelledby="github-pet-title">
          <div className="section-head">
            <h2 id="github-pet-title">{copy.githubPetTitle}</h2>
            <p>{copy.githubPetBody}</p>
          </div>
          <GitHubPetPreview
            path={copy.githubPetPath}
            nameplate={copy.githubPetNameplate}
            label={copy.githubPetPreviewLabel}
          />
          <ol className="gh-steps">
            {copy.githubPetSteps.map((step) => (
              <li key={step.title}>
                <h3>{step.title}</h3>
                <p>{step.body}</p>
              </li>
            ))}
          </ol>
          <p className="gh-after">{copy.githubPetAuto}</p>
          <div className="gh-adjust">
            <h3>{copy.githubPetAdjustTitle}</h3>
            <p>{copy.githubPetAdjustApp}</p>
            <p>{copy.githubPetAdjustReadme}</p>
            <pre>
              <code>{`<div align="center">
<a href="https://pokeailday.com/#github-pet">
  <img src="./pokeailday-pet.gif" alt="${copy.githubPetCodeAlt}" width="450" />
</a>
</div>`}</code>
            </pre>
            <ul>
              {copy.githubPetAdjustNotes.map((note) => (
                <li key={note.code}>
                  <code>{note.code}</code> {note.body}
                </li>
              ))}
            </ul>
          </div>
          <p className="gh-privacy">{copy.githubPetPrivacy}</p>
        </section>

        <div className="wrap news-faq">
        <UpdateNews
          locale={locale}
          title={copy.updatesTitle}
          earlier={copy.updatesEarlier}
        />

        <section className="section faq" id="faq">
          <h2>{copy.faqTitle}</h2>
          <div>
            {[
              [copy.faqTokensQuestion, copy.faqTokensAnswer],
              [copy.faqPrivacyQuestion, copy.faqPrivacyAnswer],
              [
                copy.faqInstallQuestion,
                downloadUrl
                  ? copy.downloadAvailableNote
                  : copy.faqInstallAnswer,
              ],
              [copy.faqOfficialQuestion, copy.faqOfficialAnswer],
            ].map(([question, answer]) => (
              <details key={question}>
                <summary>
                  {question}
                  <span className="plus" aria-hidden="true" />
                </summary>
                <p>{answer}</p>
              </details>
            ))}
          </div>
        </section>

        </div>

        <section className="download" id="download">
          <div className="wrap download-inner">
            <div className="download-copy">
              <h2>{copy.downloadPick}</h2>
              <p>
                {downloadUrl ? copy.downloadAvailableNote : copy.downloadBody}
              </p>
              {!windowsUrl && <p>{copy.windowsNote}</p>}
            </div>
            <Platforms
              copy={copy}
              downloadUrl={downloadUrl}
              windowsUrl={windowsUrl}
              locale={locale}
              placement="download_section"
            />
            <div className="download-help">
              <p>{copy.downloadNews}</p>
              {downloadUrl && <p>{copy.downloadAlreadyInstalled}</p>}
            </div>
          </div>
        </section>
      </main>
      <footer className="wrap">
        <a className="brand" href={home}>
          <Mark />
          <span>PokeAIlday</span>
        </a>
        <p>
          {copy.footerUnofficial}
          <br />
          {copy.footerNonprofit}
          <br />
          {copy.footerRights}
        </p>
      </footer>
    </>
  );
}
