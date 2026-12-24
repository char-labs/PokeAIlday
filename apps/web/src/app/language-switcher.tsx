"use client";

import { useEffect, useRef, useState } from "react";
import type { Locale } from "./messages";

export default function LanguageSwitcher({
  locale,
  label,
  path = "",
}: {
  locale: Locale;
  label: string;
  /** The page after the language root, such as "updates/". */
  path?: string;
}) {
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open) return;
    function dismiss(event: PointerEvent) {
      if (!root.current?.contains(event.target as Node)) setOpen(false);
    }
    document.addEventListener("pointerdown", dismiss);
    return () => document.removeEventListener("pointerdown", dismiss);
  }, [open]);

  return (
    <div
      className="language-switcher"
      role="group"
      aria-label={label}
      ref={root}
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget)) setOpen(false);
      }}
      onKeyDown={(event) => {
        if (event.key === "Escape") {
          setOpen(false);
          trigger.current?.focus();
        }
      }}
    >
      <button
        className="button compact"
        type="button"
        lang={locale}
        ref={trigger}
        aria-expanded={open}
        aria-controls="language-options"
        onClick={() => setOpen(!open)}
      >
        {label}
        <svg width="10" height="7" viewBox="0 0 10 7" aria-hidden="true">
          <path d="M0 0h10L5 7z" fill="currentColor" />
        </svg>
      </button>
      <div id="language-options" className="language-options" hidden={!open}>
        <a
          href={`/${path}`}
          lang="ko"
          hrefLang="ko"
          aria-current={locale === "ko" ? "page" : undefined}
        >
          한국어
        </a>
        <a
          href={`/en/${path}`}
          lang="en"
          hrefLang="en"
          aria-current={locale === "en" ? "page" : undefined}
        >
          English
        </a>
      </div>
    </div>
  );
}
