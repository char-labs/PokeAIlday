"use client";

import { useEffect, type ReactNode } from "react";
import { noticeStorageKey } from "./site";

function setDismissed(dismissed: boolean) {
  document.documentElement.toggleAttribute("data-notice-dismissed", dismissed);
}

export default function SiteNotice({
  id,
  closeLabel,
  children,
}: {
  id: string;
  closeLabel: string;
  children: ReactNode;
}) {
  const storageKey = noticeStorageKey(id);

  useEffect(() => {
    function readDismissal() {
      try {
        setDismissed(localStorage.getItem(storageKey) === "1");
      } catch {
        setDismissed(false);
      }
    }

    function onStorage(event: StorageEvent) {
      if (event.key === storageKey || event.key === null) {
        readDismissal();
      }
    }

    window.addEventListener("storage", onStorage);
    readDismissal();
    return () => window.removeEventListener("storage", onStorage);
  }, [storageKey]);

  function dismiss() {
    setDismissed(true);
    try {
      localStorage.setItem(storageKey, "1");
    } catch {
      // Blocked storage limits dismissal to this page.
    }
  }

  return (
    <div className="site-notice" role="note">
      <div className="site-notice-row wrap">
        <p>{children}</p>
        <button type="button" aria-label={closeLabel} onClick={dismiss}>
          <span aria-hidden="true">×</span>
        </button>
      </div>
    </div>
  );
}
