import type { Metadata } from "next";
import { messages } from "../messages";
import "../globals.css";

export const metadata: Metadata = {
  title: "PokeAIlday",
  description: messages.en.description,
  alternates: { languages: { ko: "/", en: "/en/", "x-default": "/" } },
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
