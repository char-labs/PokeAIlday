import { messages, type Locale } from "./messages";
import LanguageSwitcher from "./language-switcher";
import DownloadLink, { OpenInstalledApp, WebPageVisit } from "./download-link";
import DownloadMenu from "./download-menu";
import PartyPreview from "./party-preview";
import { siteUrl } from "./site";
const repository = "https://github.com/char-labs/pokeAIlday";
const releaseDmgUrl =
  "https://github.com/char-labs/PokeAIlday-downloads/releases/download/v0.2.11/pokeAIlday.dmg";

function Mark() {
  return <img src="/sprites/poke-ball.png" width="32" height="32" alt="" />;
}

export default function LandingPage({ locale }: { locale: Locale }) {
  const copy = messages[locale];
  const configuredUrl = (
    process.env.POKEAILDAY_DMG_URL ?? releaseDmgUrl
  ).trim();
  const downloadUrl =
    configuredUrl &&
    /^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/releases\/(?:download\/[\w.+%-]+|latest\/download)\/[\w.+%-]+\.dmg$/.test(
      configuredUrl,
    )
      ? configuredUrl
      : undefined;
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
    operatingSystem: "macOS 14 or later",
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
      <header className="site-header wrap">
        <a className="brand" href={home} aria-label={copy.home}>
          <Mark />
          <span>PokeAIlday</span>
        </a>
        <nav aria-label={copy.mainNavigation}>
          <a href="#about">{copy.aboutLink}</a>
          <a href="#guide">{copy.guideLink}</a>
          <a href="#faq">FAQ</a>
        </nav>
        <div className="header-actions">
          <LanguageSwitcher locale={locale} label={copy.languageLabel} />
          {downloadUrl ? (
            <div className="download-menu">
              <DownloadLink
                className="button compact"
                href={downloadUrl}
                locale={locale}
                placement="header"
              >
                {copy.downloadMenu.button}
              </DownloadLink>
            </div>
          ) : (
            <DownloadMenu labels={copy.downloadMenu} />
          )}
        </div>
      </header>
      <main id="main">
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
          <PartyPreview labels={copy.preview} />
        </section>
        <div className="route-strip">
          <div className="wrap">
            <span>{copy.routeWork}</span>
            <span>{copy.routeXP}</span>
            <span>{copy.routeLevel}</span>
            <a href="#about">{copy.routeAbout}</a>
          </div>
        </div>

        <section className="section wrap about" id="about">
          <div>
            <h2>
              {copy.aboutTitle}
              <br />
              {copy.aboutAccent}
            </h2>
            <p>{copy.aboutBody}</p>
          </div>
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
              <h3>{copy.privacyTitle}</h3>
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
                  <th scope="row">Claude Desktop · ChatGPT</th>
                  <td data-label={copy.growthColumn}>{copy.desktopActivity}</td>
                  <td data-label={copy.noteColumn}>{copy.desktopNote}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section className="section wrap guide" id="guide">
          <div>
            <h2>{copy.guideTitle}</h2>
            <p>
              {copy.guideBody}
              <br />
              {downloadUrl ? copy.downloadAvailableNote : copy.guideRelease}
            </p>
            {downloadUrl ? (
              <DownloadLink
                className="text-link"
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
            )}
          </div>
          <ol>
            <li>
              <span>01</span>
              <div>
                <h3>{copy.getDMG}</h3>
                <p>
                  {downloadUrl ? copy.downloadAvailableNote : copy.getDMGBody}
                </p>
              </div>
            </li>
            <li>
              <span>02</span>
              <div>
                <h3>{copy.moveApp}</h3>
                <p>{copy.moveAppBody}</p>
              </div>
            </li>
            <li>
              <span>03</span>
              <div>
                <h3>{copy.openApp}</h3>
                <p>{copy.openAppBody}</p>
                {downloadUrl && (
                  <OpenInstalledApp>{copy.openInstalledApp}</OpenInstalledApp>
                )}
              </div>
            </li>
          </ol>
        </section>

        <section className="section wrap faq" id="faq">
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
                  <span aria-hidden="true">+</span>
                </summary>
                <p>{answer}</p>
              </details>
            ))}
          </div>
        </section>

        <section className="download" id="download">
          <div className="wrap download-inner">
            <div>
              <h2>{downloadUrl ? copy.downloadDmg : copy.downloadTitle}</h2>
              <p>
                {downloadUrl ? copy.downloadAvailableNote : copy.downloadBody}
                <br />
                {copy.downloadNews}
              </p>
              {downloadUrl && <p>{copy.downloadAlreadyInstalled}</p>}
            </div>
            <div className="download-action">
              {downloadUrl ? (
                <DownloadLink
                  className="button"
                  href={downloadUrl}
                  locale={locale}
                  placement="download_section"
                >
                  {copy.downloadDmg}
                </DownloadLink>
              ) : (
                <>
                  <span className="release-status">{copy.downloadStatus}</span>
                  <a className="button" href={repository}>
                    {copy.githubDevelopment}
                    <span aria-hidden="true">↗</span>
                  </a>
                  <p>{copy.downloadNote}</p>
                </>
              )}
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
