export function acquisitionChannel(referrer: string, site: string) {
  if (!referrer) return "direct_or_unknown";
  let host: string;
  try {
    host = new URL(referrer).hostname;
  } catch {
    return "direct_or_unknown";
  }
  if (!host || host === site) return "direct_or_unknown";
  if (host === "github.com" || host.endsWith(".github.com")) return "github";
  if (/(^|\.)(google\.(com|co\.kr|co\.jp)|bing\.com|naver\.com|daum\.net|duckduckgo\.com|search\.yahoo\.com)$/.test(host)) return "search";
  return "other";
}
