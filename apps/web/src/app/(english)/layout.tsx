import type { Metadata } from "next";
import { preload } from "react-dom";
import { messages } from "../messages";
import { shareImageAlt, shareImageSize } from "../share-image";
import { noticeBootScript, siteUrl, themeBootScript } from "../site";
import "../globals.css";

const shareImage = {
  url: "/en/og-image.png",
  ...shareImageSize,
  alt: shareImageAlt("en"),
};

export const metadata: Metadata = {
  metadataBase: new URL(siteUrl),
  title: messages.en.seoTitle,
  description: messages.en.description,
  alternates: {
    canonical: "/en/",
    languages: { ko: "/", en: "/en/", "x-default": "/" },
  },
  openGraph: {
    type: "website",
    siteName: "PokeAIlday",
    title: messages.en.seoTitle,
    description: messages.en.description,
    url: "/en/",
    locale: "en_US",
    images: [shareImage],
  },
  twitter: {
    card: "summary_large_image",
    title: messages.en.seoTitle,
    description: messages.en.description,
    images: [shareImage],
  },
  icons: {
    icon: [{ url: "/icon.png", type: "image/png", sizes: "32x32" }],
    apple: [{ url: "/apple-icon.png", type: "image/png", sizes: "180x180" }],
  },
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  // Fetch the pixel font with the HTML so text does not repaint from a fallback font.
  for (const href of ["/fonts/Galmuri11.woff2", "/fonts/Galmuri11-Bold.woff2"]) {
    preload(href, { as: "font", type: "font/woff2", crossOrigin: "anonymous" });
  }
  return (
    <html lang="en" suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: themeBootScript }} />
        {messages.en.siteNotice && (
          <script
            dangerouslySetInnerHTML={{
              __html: noticeBootScript(messages.en.siteNotice.id),
            }}
          />
        )}
      </head>
      <body>{children}</body>
    </html>
  );
}
