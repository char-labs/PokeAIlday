import HeaderMenu from "./header-menu";
import type { Locale } from "./messages";

export default function LanguageSwitcher({
  locale,
  label,
  path = "",
}: {
  locale: Locale;
  label: string;
  /** The page after the language root, such as "updates/". */
  path?: string;
}) {
  return (
    <HeaderMenu
      id="language-options"
      className="language-switcher"
      label={label}
      lang={locale}
    >
      <a
        href={`/${path}`}
        lang="ko"
        hrefLang="ko"
        aria-current={locale === "ko" ? "page" : undefined}
      >
        한국어
      </a>
      <a
        href={`/en/${path}`}
        lang="en"
        hrefLang="en"
        aria-current={locale === "en" ? "page" : undefined}
      >
        English
      </a>
    </HeaderMenu>
  );
}
