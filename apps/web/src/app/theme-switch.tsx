"use client";

import { useEffect, useState } from "react";
import { themeKey } from "./site";

export default function ThemeSwitch({ label }: { label: string }) {
  const [isNight, setIsNight] = useState(false);

  useEffect(() => {
    setIsNight(document.documentElement.dataset.theme === "night");
  }, []);

  function toggle() {
    const next = !isNight;
    setIsNight(next);
    if (next) document.documentElement.dataset.theme = "night";
    else delete document.documentElement.dataset.theme;
    try {
      if (next) localStorage.setItem(themeKey, "night");
      else localStorage.removeItem(themeKey);
    } catch {
      // Blocked storage keeps the choice for this page only.
    }
  }

  return (
    <button
      type="button"
      className="theme-switch"
      role="switch"
      aria-checked={isNight}
      aria-label={label}
      title={label}
      onClick={toggle}
    >
      <span className="theme-track" aria-hidden="true">
        <svg className="theme-sun" width="14" height="14" viewBox="0 0 7 7">
          <path
            d="M3 0h1v1H3zM3 6h1v1H3zM0 3h1v1H0zM6 3h1v1H6zM2 2h3v3H2z"
            fill="currentColor"
          />
        </svg>
        <svg className="theme-moon" width="14" height="14" viewBox="0 0 7 7">
          <path d="M2 0h3v1H3v1H2v3h1v1h2v1H2V6H1V5H0V2h1V1h1z" fill="currentColor" />
        </svg>
        <span className="theme-thumb" />
      </span>
    </button>
  );
}
