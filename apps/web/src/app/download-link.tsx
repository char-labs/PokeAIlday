"use client";

import { useEffect, useRef, useState, type MouseEvent, type ReactNode } from "react";
import { acquisitionChannel } from "./acquisition";
import type { Locale } from "./messages";

type DownloadLinkProps = {
  href: string;
  className: string;
  locale: Locale;
  placement: "hero" | "github_pet" | "guide" | "download_section" | "header" | "updates_page";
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

function firstChannel(trafficType: "qa" | "production") {
  const key = `${sessionKey}.${trafficType}.channel`;
  const channel = acquisitionChannel(document.referrer, window.location.hostname);
  try {
    const saved = window.sessionStorage.getItem(key);
    if (saved && ["github", "search", "other", "direct_or_unknown"].includes(saved)) return saved;
    window.sessionStorage.setItem(key, channel);
  } catch {
    // With session storage disabled the current page is the only attribution available.
  }
  return channel;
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
            acquisitionChannel: firstChannel(trafficType),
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

type Chip = "Apple Silicon" | "Intel";
type ChipHints = {
  getHighEntropyValues(hints: string[]): Promise<{ architecture?: string }>;
};

// Whether this is a desktop Mac, and its chip when the browser tells (Chromium only; Safari and Firefox hide it).
// The one installer runs on both chips, so an unknown chip changes only the label. Nothing here is sent anywhere.
function useMac() {
  const [mac, setMac] = useState(false);
  const [chip, setChip] = useState<Chip>();
  useEffect(() => {
    // An iPad also calls itself a Macintosh, but has a touch screen.
    if (!/Macintosh/.test(navigator.userAgent) || navigator.maxTouchPoints > 1) return;
    setMac(true);
    (navigator as Navigator & { userAgentData?: ChipHints }).userAgentData
      ?.getHighEntropyValues(["architecture"])
      .then(({ architecture }) => {
        if (architecture === "arm") setChip("Apple Silicon");
        else if (architecture === "x86") setChip("Intel");
      })
      .catch(() => {});
  }, []);
  return { mac, chip };
}

/** The macOS slot's action, naming this Mac's chip when it is known. */
export function MacAction({ label, labelFor }: { label: string; labelFor: string }) {
  const { chip } = useMac();
  return chip ? labelFor.replace("{chip}", chip) : label;
}

/** Downloads the app at once on a Mac; anywhere else it leads to the section that lists every system. */
export function SmartDownload({
  url,
  section,
  children,
  ...link
}: Omit<DownloadLinkProps, "href" | "platform"> & { url: string | undefined; section: string }) {
  const { mac } = useMac();
  if (mac && url) {
    return (
      <DownloadLink {...link} href={url}>
        {children}
      </DownloadLink>
    );
  }
  return (
    <a className={link.className} href={section}>
      {children}
    </a>
  );
}
