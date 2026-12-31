import { messages, type Locale } from "./messages";
import DownloadLink, { MacAction, SmartDownload, WebPageVisit } from "./download-link";
import PartyPreview from "./party-preview";
import GitHubPetPreview from "./github-pet-preview";
import { ExpCutscene, LevelCutscene, WorkCutscene } from "./cutscenes";
import PlayWhenVisible from "./play-when-visible";
import UpdateNews from "./update-news";
import { SiteFooter, SiteHeader } from "./site-chrome";
import Footage from "./footage";
import SiteNotice from "./site-notice";
import { siteUrl } from "./site";
const repository = "https://github.com/char-yb/pokeAIlday";
const releaseDmgUrl =
  "https://github.com/char-yb/PokeAIlday-downloads/releases/download/v1.0.1/pokeAIlday.dmg";
// Windows test builds. An empty value (or POKEAILDAY_WINDOWS_X64_URL,
// POKEAILDAY_WINDOWS_ARM64_URL) shows the build as in development.
const releaseWindowsX64Url =
  "https://github.com/char-yb/PokeAIlday-downloads/releases/download/v1.0.1/pokeailday-x64.exe";
const releaseWindowsArmUrl =
  "https://github.com/char-yb/PokeAIlday-downloads/releases/download/v1.0.1/pokeailday-arm64.exe";
const windowsFiles = ["exe"];
const githubReleaseAsset =
  /^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/releases\/(?:download\/[\w.+%-]+|latest\/download)\/[\w.+%-]+\.(dmg|exe)$/;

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

export const macDownloadUrl = () =>
  releaseUrl(process.env.POKEAILDAY_DMG_URL, releaseDmgUrl, ["dmg"]);

export const windowsDownloadUrls = () => ({
  windowsX64Url: releaseUrl(
    process.env.POKEAILDAY_WINDOWS_X64_URL,
    releaseWindowsX64Url,
    windowsFiles,
  ),
  windowsArmUrl: releaseUrl(
    process.env.POKEAILDAY_WINDOWS_ARM64_URL,
    releaseWindowsArmUrl,
    windowsFiles,
  ),
});

type SiteCopy = (typeof messages)[Locale];

// macOS and Windows side by side; without a Windows URL its slot says it is in development.
function Platforms({
  copy,
  downloadUrl,
  windowsX64Url,
  windowsArmUrl,
  locale,
  placement,
}: {
  copy: SiteCopy;
  downloadUrl: string | undefined;
  windowsX64Url: string | undefined;
  windowsArmUrl: string | undefined;
  locale: Locale;
  placement: "hero" | "download_section";
}) {
  const mac = (
    <>
      <strong>{copy.macPlatform}</strong>
      <span>
        {downloadUrl ? (
          <MacAction label={copy.macAction} labelFor={copy.macActionFor} />
        ) : (
          copy.downloadStatus
        )}
      </span>
    </>
  );
  const windows = [
    { name: copy.downloadMenu.windowsX64, url: windowsX64Url },
    { name: copy.downloadMenu.windowsArm, url: windowsArmUrl },
  ].filter(({ url }) => url);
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
        {windows.map(({ name, url }) => (
          <DownloadLink
            key={name}
            className="platform is-ready"
            href={url!}
            locale={locale}
            placement={placement}
            platform="windows"
          >
            <strong>{name}</strong>
            <span>{copy.windowsAction}</span>
          </DownloadLink>
        ))}
        {windows.length === 0 && (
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
  const downloadUrl = macDownloadUrl();
  const { windowsX64Url, windowsArmUrl } = windowsDownloadUrls();
  const hasWindows = Boolean(windowsX64Url || windowsArmUrl);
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
    operatingSystem: hasWindows ? "macOS 14 or later, Windows 10 or later" : "macOS 14 or later",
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
      <SiteHeader locale={locale} downloadUrl={downloadUrl} windowsX64Url={windowsX64Url} windowsArmUrl={windowsArmUrl} />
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
              <SmartDownload url={downloadUrl} section="#download" className="button" locale={locale} placement="hero">
                {copy.getFree}
              </SmartDownload>
              <a className="text-link" href="#play">{copy.seePlay}</a>
            </div>
            <p className="hero-note">
              {copy.heroTools}
              <br />
              <a className="text-link" href="#github-pet">{copy.seeProfile}</a>
            </p>
          </div>
          <div className="hero-device">
            <PartyPreview labels={copy.preview}>
              <Platforms
                copy={copy}
                downloadUrl={downloadUrl}
                windowsX64Url={windowsX64Url}
                windowsArmUrl={windowsArmUrl}
                locale={locale}
                placement="hero"
              />
            </PartyPreview>
            {downloadUrl && (
              <p className="device-note">
                {copy.downloadAvailableNote}
                {hasWindows && (
                  <>
                    <br />
                    {copy.windowsAvailableNote}
                  </>
                )}
              </p>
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
            </li>
            <li>
              <div className="scene"><ExpCutscene /></div>
            </li>
            <li>
              <div className="scene"><LevelCutscene /></div>
            </li>
          </PlayWhenVisible>
          <div className="editorial">
            <article>
              <h3>
                {copy.tokensTitle}
              </h3>
              <p>{copy.tokensBody}</p>
            </article>
            <article>
              <h3>
                {copy.desktopTitle}
              </h3>
              <p>{copy.desktopBody}</p>
            </article>
            <article>
              <h3>
                {copy.privacyTitle}
              </h3>
              <p>{copy.privacyBody}</p>
            </article>
          </div>
        </section>

        <section className="section wrap play" id="play" aria-labelledby="play-title">
          <div className="section-head">
            <h2 id="play-title">{copy.playTitle}</h2>
            <p>{copy.playBody}</p>
            <a className="text-link" href={`${home}guide/`}>{copy.viewGuide}</a>
          </div>
          <Footage clip="battle" locale={locale} />
          <Footage clip="encounter" locale={locale} />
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
                  <th scope="row">Cursor · Gemini CLI · GitHub Copilot CLI · Antigravity · OpenCode</th>
                  <td data-label={copy.growthColumn}>{copy.cliActivity}</td>
                  <td data-label={copy.noteColumn}>{copy.otherToolsNote}</td>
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

        <section className="section wrap github-pet" id="github-pet" aria-labelledby="github-pet-title">
          <div className="section-head">
            <h2 id="github-pet-title">{copy.githubPetTitle}</h2>
            <p>{copy.githubPetBody}</p>
            <SmartDownload url={downloadUrl} section="#download" className="button compact" locale={locale} placement="github_pet">
              {copy.getFree}
            </SmartDownload>
          </div>
          <GitHubPetPreview
            locale={locale}
            path={copy.githubPetPath}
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
          all={copy.updatesAll}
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
                  ? `${copy.downloadAvailableNote}${hasWindows ? ` / ${copy.windowsAvailableNote}` : ""}`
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
              {hasWindows ? (
                <p>{copy.windowsAvailableNote}</p>
              ) : (
                <p>{copy.windowsNote}</p>
              )}
            </div>
            <Platforms
              copy={copy}
              downloadUrl={downloadUrl}
              windowsX64Url={windowsX64Url}
              windowsArmUrl={windowsArmUrl}
              locale={locale}
              placement="download_section"
            />
            <div className="download-help">
              <p>{copy.downloadNews}</p>
              {downloadUrl && <p>{copy.downloadAlreadyInstalled}</p>}
              {hasWindows && (
                <p>
                  {copy.windowsInstall}
                </p>
              )}
            </div>
          </div>
        </section>
      </main>
      <SiteFooter locale={locale} />
    </>
  );
}
