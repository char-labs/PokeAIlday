import type { MetadataRoute } from "next";
import { siteUrl } from "./site";

export const dynamic = "force-static";

export default function sitemap(): MetadataRoute.Sitemap {
  const languages = { ko: `${siteUrl}/`, en: `${siteUrl}/en/` };
  return [`${siteUrl}/`, `${siteUrl}/en/`].map((url) => ({
    url,
    alternates: { languages },
  }));
}
