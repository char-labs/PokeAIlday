"use client";

import { useEffect, useRef, type MouseEvent, type ReactNode } from "react";
import type { Locale } from "./messages";

type DownloadLinkProps = {
  href: string;
  className: string;
  locale: Locale;
  placement: "hero" | "guide" | "download_section";
  // Sent only for non-macOS links, so existing macOS download events keep their shape.
  platform?: "windows";
  children: ReactNode;
};

const sessionKey = "pokeailday.web.analytics";
const qaSessionKey = `${sessionKey}.qa`;
const sessionIds: Partial<Record<"qa" | "production", string>> = {};

function isQaSession() {
  const optedIn = new URLSearchParams(window.location.search).get("qa") === "1";
  try {
    if (optedIn) window.sessionStorage.setItem(qaSessionKey, "1");
    return optedIn || window.sessionStorage.getItem(qaSessionKey) === "1";
  } catch {
    return optedIn;
  }
}

function getSessionId(trafficType: "qa" | "production") {
  const cached = sessionIds[trafficType];
  if (cached) return cached;

  const key = trafficType === "qa" ? `${qaSessionKey}.id` : sessionKey;
  let id: string = window.crypto.randomUUID();
  try {
    const stored = window.sessionStorage.getItem(key);
    if (stored) id = stored;
    else window.sessionStorage.setItem(key, id);
  } catch {
    // A blocked storage API limits the ID to the current page.
  }
  sessionIds[trafficType] = id;
  return id;
}

function trackWebEvent(
  event: "web_page_viewed" | "download_clicked",
  locale: Locale,
  placement?: DownloadLinkProps["placement"],
  platform?: DownloadLinkProps["platform"],
) {
  const token = process.env.NEXT_PUBLIC_POKEAILDAY_MIXPANEL_TOKEN?.trim();
  if (!token || !window.crypto.randomUUID || navigator.doNotTrack === "1")
    return;

  const trafficType = isQaSession() ? "qa" : "production";

  void fetch("https://api.mixpanel.com/track?ip=0", {
    method: "POST",
    mode: "no-cors",
    credentials: "omit",
    referrerPolicy: "no-referrer",
    keepalive: true,
    body: new URLSearchParams({
      data: JSON.stringify([
        {
          event,
          properties: {
            token,
            distinct_id: getSessionId(trafficType).toUpperCase(),
            traffic_type: trafficType,
            $insert_id: window.crypto.randomUUID(),
            time: Date.now(),
            source: "web",
            locale,
            ...(placement && { placement }),
            ...(platform && { platform }),
          },
        },
      ]),
    }),
  }).catch(() => {
    // Analytics failures must not interrupt navigation.
  });
}

export function WebPageVisit({ locale }: { locale: Locale }) {
  const recorded = useRef(false);
  useEffect(() => {
    if (recorded.current) return;
    recorded.current = true;
    trackWebEvent("web_page_viewed", locale);
  }, [locale]);
  return null;
}

export function OpenInstalledApp({ children }: { children: ReactNode }) {
  function openApp() {
    const token = process.env.NEXT_PUBLIC_POKEAILDAY_MIXPANEL_TOKEN?.trim();
    if (!token || !window.crypto.randomUUID || navigator.doNotTrack === "1") {
      window.location.href = "pokeailday://onboarding";
      return;
    }
    const trafficType = isQaSession() ? "qa" : "production";
    const query = new URLSearchParams({
      id: getSessionId(trafficType).toUpperCase(),
      traffic_type: trafficType,
    });
    window.location.href = `pokeailday://onboarding?${query}`;
  }

  return (
    <button type="button" className="button compact" onClick={openApp}>
      {children}
    </button>
  );
}

export default function DownloadLink({
  href,
  className,
  locale,
  placement,
  platform,
  children,
}: DownloadLinkProps) {
  function trackDownload(event: MouseEvent<HTMLAnchorElement>) {
    if (event.defaultPrevented || event.button > 1) return;
    trackWebEvent("download_clicked", locale, placement, platform);
  }

  return (
    <a
      className={className}
      href={href}
      onClick={trackDownload}
      onAuxClick={trackDownload}
    >
      {children}
    </a>
  );
}
