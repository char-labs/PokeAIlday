import type { Metadata } from "next";
import type { Locale } from "./messages";
import { shareImageAlt, shareImageSize } from "./share-image";

/** Metadata of a page below the language root; `path` ends with a slash. */
export function pageMetadata(locale: Locale, path: string, title: string, description: string): Metadata {
  const home = locale === "ko" ? "/" : "/en/";
  const images = [{ url: `${home}og-image.png`, ...shareImageSize, alt: shareImageAlt(locale) }];
  return {
    title,
    description,
    alternates: {
      canonical: `${home}${path}`,
      languages: { ko: `/${path}`, en: `/en/${path}`, "x-default": `/${path}` },
    },
    openGraph: {
      title,
      description,
      type: "website",
      siteName: "PokeAIlday",
      url: `${home}${path}`,
      locale: locale === "ko" ? "ko_KR" : "en_US",
      images,
    },
    twitter: { title, description, card: "summary_large_image", images },
  };
}
