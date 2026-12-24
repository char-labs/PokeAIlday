"use client";

import { useEffect, useState } from "react";
import { readDevice, webglRenderer, type Device } from "./device";
import DownloadLink from "./download-link";
import HeaderMenu from "./header-menu";
import type { Locale, SiteCopy } from "./messages";

export default function DownloadMenu({
  locale,
  copy,
  macUrl,
  windowsX64Url,
  windowsArmUrl,
}: {
  locale: Locale;
  copy: SiteCopy["downloadMenu"];
  macUrl: string | undefined;
  windowsX64Url: string | undefined;
  windowsArmUrl: string | undefined;
}) {
  const [device, setDevice] = useState<Device>();

  useEffect(() => {
    let active = true;
    void readDevice(navigator, webglRenderer).then((found) => {
      if (active) setDevice(found);
    });
    return () => {
      active = false;
    };
  }, []);

  const options = [
    {
      name: copy.mac,
      note: copy.macNote,
      url: macUrl,
      // One DMG covers both chips.
      match: device?.os === "mac",
    },
    {
      name: copy.windowsX64,
      note: copy.windowsX64Note,
      url: windowsX64Url,
      platform: "windows" as const,
      match: device?.os === "windows" && device.arch === "x86",
    },
    {
      name: copy.windowsArm,
      note: copy.windowsArmNote,
      url: windowsArmUrl,
      platform: "windows" as const,
      match: device?.os === "windows" && device.arch === "arm",
    },
  ];

  return (
    <HeaderMenu
      id="download-options"
      className="header-download"
      label={copy.button}
    >
      <p className="download-device">
        {device ? copy.device[device.os][device.arch ?? "unknown"] : copy.pick}
      </p>
      {options.map(({ name, note, url, platform, match }) => {
        const body = (
          <>
            <strong>{name}</strong>
            {match && <em>{copy.thisDevice}</em>}
            <span>{url ? note : `${note}, ${copy.soon}`}</span>
          </>
        );
        const className = `download-option${match ? " is-match" : ""}`;
        return url ? (
          <DownloadLink
            key={name}
            className={className}
            href={url}
            locale={locale}
            placement="header"
            platform={platform}
          >
            {body}
          </DownloadLink>
        ) : (
          <div key={name} className={`${className} is-soon`}>
            {body}
          </div>
        );
      })}
    </HeaderMenu>
  );
}
