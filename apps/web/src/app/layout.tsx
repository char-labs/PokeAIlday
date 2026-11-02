import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "PokeAIlday",
  description: "개발자의 AI 토큰 활동을 경험치로 바꾸는 macOS 데스크톱 펫",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="ko">
      <body>{children}</body>
    </html>
  );
}
