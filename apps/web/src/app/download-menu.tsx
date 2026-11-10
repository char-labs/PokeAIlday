"use client";

import { useEffect, useRef, useState } from "react";

import type { SiteCopy } from "./messages";

export default function DownloadMenu({
  labels,
}: {
  labels: SiteCopy["downloadMenu"];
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
      className="download-menu"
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
        ref={trigger}
        className="button compact"
        type="button"
        aria-expanded={open}
        aria-controls="download-platforms"
        onClick={() => setOpen(!open)}
      >
        {labels.button}
        <svg width="10" height="7" viewBox="0 0 10 7" aria-hidden="true">
          <path d="M0 0h10L5 7z" fill="currentColor" />
        </svg>
      </button>
      <div
        id="download-platforms"
        className="download-platforms"
        hidden={!open}
      >
        <a href="#download" onClick={() => setOpen(false)}>
          <span>macOS (Apple Silicon)</span>
          <small>{labels.status}</small>
        </a>
      </div>
    </div>
  );
}
