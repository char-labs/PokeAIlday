import { messages, windowsBeta, type Locale } from "./messages";
import LanguageSwitcher from "./language-switcher";
import { SmartDownload } from "./download-link";
import DownloadMenu from "./download-menu";
import ThemeSwitch from "./theme-switch";

function Brand({ home, label }: { home: string; label?: string }) {
  return (
    <a className="brand" href={home} aria-label={label}>
      <img src="/sprites/poke-ball.png" width="32" height="32" alt="" />
      <span>PokeAIlday</span>
    </a>
  );
}

export const homePath = (locale: Locale) => (locale === "ko" ? "/" : "/en/");

/** `page` is the path after the language root; the landing page has none. */
export function SiteHeader({
  locale,
  page,
  downloadUrl,
  windowsX64Url,
  windowsArmUrl,
}: {
  locale: Locale;
  page?: "guide/" | "updates/";
  downloadUrl: string | undefined;
  windowsX64Url: string | undefined;
  windowsArmUrl: string | undefined;
}) {
  const copy = messages[locale];
  const home = homePath(locale);
  return (
    <header className="site-header wrap">
      <Brand home={home} label={copy.home} />
      <nav aria-label={copy.mainNavigation}>
        <a href={`${home}#about`}>{copy.aboutLink}</a>
        <a href={`${home}guide/`} aria-current={page === "guide/" ? "page" : undefined}>
          {copy.guideLink}
        </a>
        <a href={`${home}updates/`} aria-current={page === "updates/" ? "page" : undefined}>
          {copy.updatesLink}
        </a>
        <a href={`${home}#faq`}>FAQ</a>
      </nav>
      <div className="header-actions">
        <ThemeSwitch label={copy.themeLabel} />
        <LanguageSwitcher locale={locale} label={copy.languageLabel} path={page} />
        {windowsBeta ? (
          <DownloadMenu
            locale={locale}
            copy={copy.downloadMenu}
            macUrl={downloadUrl}
            windowsX64Url={windowsX64Url}
            windowsArmUrl={windowsArmUrl}
          />
        ) : (
          <SmartDownload
            className="button compact header-download"
            url={downloadUrl}
            section={`${home}#download`}
            locale={locale}
            placement="header"
          >
            {copy.downloadMenu.button}
          </SmartDownload>
        )}
      </div>
    </header>
  );
}

export function SiteFooter({ locale }: { locale: Locale }) {
  const copy = messages[locale];
  return (
    <footer className="wrap">
      <Brand home={homePath(locale)} />
      <p>
        {copy.footerUnofficial}
        <br />
        {copy.footerNonprofit}
        <br />
        {copy.footerRights}
      </p>
    </footer>
  );
}
