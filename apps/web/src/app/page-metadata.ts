import type { Metadata } from "next";
import type { Locale } from "./messages";
import { shareImageAlt, shareImageSize } from "./share-image";

/** The SVG stays sharp at any size; the PNGs cover browsers and home screens that cannot use it. */
export const brandIcons = {
  icon: [
    { url: "/icon.png", type: "image/png", sizes: "32x32" },
    { url: "/brand/icon.svg", type: "image/svg+xml", sizes: "any" },
  ],
  apple: [{ url: "/apple-icon.png", type: "image/png", sizes: "180x180" }],
};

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
