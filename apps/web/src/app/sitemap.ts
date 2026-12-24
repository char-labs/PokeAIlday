import type { MetadataRoute } from "next";
import { siteUrl } from "./site";

export const dynamic = "force-static";

export default function sitemap(): MetadataRoute.Sitemap {
  return ["", "guide/", "updates/"].flatMap((path) => {
    const languages = { ko: `${siteUrl}/${path}`, en: `${siteUrl}/en/${path}` };
    return Object.values(languages).map((url) => ({
      url,
      alternates: { languages },
    }));
  });
}
