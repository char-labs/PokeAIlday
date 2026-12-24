"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import type { Locale } from "./messages";

// A header button that opens a list below it. Esc, a click outside or moving focus away closes it.
export default function HeaderMenu({
  id,
  className,
  label,
  lang,
  children,
}: {
  id: string;
  className: string;
  label: string;
  lang?: Locale;
  children: ReactNode;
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
      className={`header-menu ${className}`}
      role="group"
      aria-label={label}
      ref={root}
      onBlur={(event) => {
        // Clicking plain text inside the list moves focus nowhere; keep the list open then.
        const next = event.relatedTarget;
        if (next && !event.currentTarget.contains(next)) setOpen(false);
      }}
      onKeyDown={(event) => {
        if (event.key === "Escape" && open) {
          setOpen(false);
          trigger.current?.focus();
        }
      }}
    >
      <button
        className="button compact"
        type="button"
        lang={lang}
        ref={trigger}
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen(!open)}
      >
        {label}
        <svg width="10" height="7" viewBox="0 0 10 7" aria-hidden="true">
          <path d="M0 0h10L5 7z" fill="currentColor" />
        </svg>
      </button>
      <div id={id} className="header-menu-list" hidden={!open}>
        {children}
      </div>
    </div>
  );
}
