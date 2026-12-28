import type { Metadata } from "next";
import { messages } from "./messages";
import { brandIcons } from "./page-metadata";
import { themeBootScript } from "./site";
import "./globals.css";

export const metadata: Metadata = {
  title: `404 · PokeAIlday`,
  robots: { index: false },
  icons: brandIcons,
};

// One page for both languages: the URL does not say which one the visitor reads.
export default function GlobalNotFound() {
  const { ko, en } = messages;
  return (
    <html lang="ko" suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: themeBootScript }} />
      </head>
      <body>
        <main className="lost">
          <div className="wrap lost-inner">
            <a className="brand" href="/">
              <span className="brand-logo">PokeAIlday</span>
            </a>
            <div className="lost-field" aria-hidden="true">
              <span className="on-platform">
                <img src="/sprites/143.png" width="160" height="160" alt="" />
              </span>
            </div>
            <div className="game-dialog lost-dialog">
              <p>{ko.notFoundDialog}</p>
              <span className="dialog-more" aria-hidden="true" />
            </div>
            <section className="lost-copy">
              <h1>{ko.notFoundTitle}</h1>
              <p>{ko.notFoundBody}</p>
              <a className="button" href="/">
                {ko.notFoundHome}
              </a>
            </section>
            <section className="lost-copy" lang="en">
              <h2>{en.notFoundTitle}</h2>
              <p>{en.notFoundBody}</p>
              <a className="text-link" href="/en/">
                {en.notFoundHome} →
              </a>
            </section>
          </div>
        </main>
      </body>
    </html>
  );
}
