import type { Metadata } from "next";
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
