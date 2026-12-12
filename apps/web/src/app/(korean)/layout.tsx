import type { Metadata } from "next";
import { preload } from "react-dom";
import { messages } from "../messages";
import { shareImageAlt, shareImageSize } from "../share-image";
import { noticeBootScript, siteUrl, themeBootScript } from "../site";
import "../globals.css";

const shareImage = {
  url: "/og-image.png",
  ...shareImageSize,
  alt: shareImageAlt("ko"),
};

export const metadata: Metadata = {
  metadataBase: new URL(siteUrl),
  title: messages.ko.seoTitle,
  description: messages.ko.description,
  alternates: {
    canonical: "/",
    languages: { ko: "/", en: "/en/", "x-default": "/" },
  },
  openGraph: {
    type: "website",
    siteName: "PokeAIlday",
    title: messages.ko.seoTitle,
    description: messages.ko.description,
    url: "/",
    locale: "ko_KR",
    images: [shareImage],
  },
  twitter: {
    card: "summary_large_image",
    title: messages.ko.seoTitle,
    description: messages.ko.description,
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
    <html lang="ko" suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: themeBootScript }} />
        {messages.ko.siteNotice && (
          <script
            dangerouslySetInnerHTML={{
              __html: noticeBootScript(messages.ko.siteNotice.id),
            }}
          />
        )}
      </head>
      <body>{children}</body>
    </html>
  );
}
