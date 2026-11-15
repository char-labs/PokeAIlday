export const siteUrl = (
  process.env.POKEAILDAY_SITE_URL ?? "https://pokeailday.vercel.app"
).replace(/\/$/, "");
