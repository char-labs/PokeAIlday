import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "PokeAIlday",
  description: "AI와 함께하는 작업에 반응하고 성장하는 macOS 데스크톱 펫",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="ko">
      <body>{children}</body>
    </html>
  );
}
