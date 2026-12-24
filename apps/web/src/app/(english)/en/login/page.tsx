import type { Metadata } from "next";
import LoginChoice from "../../../login-choice";
import { messages } from "../../../messages";

const copy = messages.en;

export const metadata: Metadata = {
  title: copy.accountLogin.title,
  referrer: "no-referrer",
  robots: { index: false, follow: false },
};

export default function Login() {
  return (
    <LoginChoice
      locale="en"
      copy={copy.accountLogin}
      themeLabel={copy.themeLabel}
    />
  );
}
