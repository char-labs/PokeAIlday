import type { Metadata } from "next";
import { messages, type Locale } from "./messages";
import updates, { changes, updateDate, type Update } from "./updates";
import { SmartDownload } from "./download-link";
import { macDownloadUrl } from "./landing-page";
import Footage, { type Clip } from "./footage";
import { homePath, SiteFooter, SiteHeader } from "./site-chrome";
import { shareImageAlt, shareImageSize } from "./share-image";

// What each 0.x line was about, with a clip of something it brought. A new line shows its number until it is added here.
const lines: Record<string, { title: Record<Locale, string>; clip: Clip }> = {
  "0.4": {
    title: {
      ko: "성도 지방, 그리고 GitHub 프로필 펫",
      en: "Johto, and a pet for your GitHub profile",
    },
    clip: "gym",
  },
  "0.3": {
    title: { ko: "라운지와 들판, 근처 대전", en: "The Lounge, the field and nearby battles" },
    clip: "encounter",
  },
  "0.2": {
    title: { ko: "원작처럼 시작하는 배틀, 근처 교환", en: "Battles that open like the originals, and nearby trades" },
    clip: "battle",
  },
  "0.1": {
    title: { ko: "첫 공개, 그리고 진화 장면", en: "The first release, and evolution scenes" },
    clip: "evolution",
  },
};
// Clips shown inside one version's own notes.
const versionClips: Record<string, Clip> = { "0.4.0": "hatch" };

const groups = updates.reduce<{ line: string; entries: Update[] }[]>((result, entry) => {
  const line = entry.version.split(".").slice(0, 2).join(".");
  if (result.at(-1)?.line !== line) result.push({ line, entries: [] });
  result.at(-1)!.entries.push(entry);
  return result;
}, []);

export function releaseMetadata(locale: Locale): Metadata {
  const copy = messages[locale];
  const home = homePath(locale);
  const shared = { title: copy.releasesSeoTitle, description: copy.releasesDescription };
  const images = [{ url: `${home}og-image.png`, ...shareImageSize, alt: shareImageAlt(locale) }];
  return {
    ...shared,
    alternates: {
      canonical: `${home}updates/`,
      languages: { ko: "/updates/", en: "/en/updates/", "x-default": "/updates/" },
    },
    openGraph: {
      ...shared,
      type: "website",
      siteName: "PokeAIlday",
      url: `${home}updates/`,
      locale: locale === "ko" ? "ko_KR" : "en_US",
      images,
    },
    twitter: { ...shared, card: "summary_large_image", images },
  };
}

export default function ReleaseNotes({ locale }: { locale: Locale }) {
  const copy = messages[locale];
  const downloadUrl = macDownloadUrl();
  return (
    <>
      <a className="skip" href="#main">
        {copy.skip}
      </a>
      <SiteHeader locale={locale} page="updates/" downloadUrl={downloadUrl} />
      <main id="main" className="wrap releases">
        <div className="releases-head">
          <h1>{copy.updatesTitle}</h1>
          <p>
            {copy.releasesLatest} <strong>v{updates[0].version}</strong>
          </p>
          <SmartDownload
            className="button"
            url={downloadUrl}
            section={`${homePath(locale)}#download`}
            locale={locale}
            placement="updates_page"
          >
            {copy.releasesGet}
          </SmartDownload>
          <nav aria-label={copy.releasesJump}>
            {groups.map(({ line }) => (
              <a key={line} href={`#v${line}`}>
                {line}
              </a>
            ))}
          </nav>
        </div>
        {groups.map(({ line, entries }) => (
          <section className="release-line" id={`v${line}`} key={line} aria-labelledby={`v${line}-title`}>
            <div className="release-line-head">
              <h2 id={`v${line}-title`}>
                <span>{line}</span> {lines[line]?.title[locale]}
              </h2>
              {lines[line] && <Footage clip={lines[line].clip} locale={locale} />}
            </div>
            <ol>
              {entries.map((entry) => (
                <li id={`v${entry.version}`} key={entry.version}>
                  <div className="update-meta">
                    <h3>v{entry.version}</h3>
                    <time dateTime={entry.date}>{updateDate(entry)}</time>
                  </div>
                  <ul>
                    {changes(entry, locale).map((change) => (
                      <li key={change}>{change}</li>
                    ))}
                  </ul>
                  {versionClips[entry.version] && (
                    <Footage clip={versionClips[entry.version]} locale={locale} />
                  )}
                </li>
              ))}
            </ol>
          </section>
        ))}
        <p className="releases-help">{copy.releasesHelp}</p>
      </main>
      <SiteFooter locale={locale} />
    </>
  );
}
