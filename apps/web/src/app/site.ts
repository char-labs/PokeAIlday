export const siteUrl = (
  process.env.POKEAILDAY_SITE_URL ?? "https://pokeailday.com"
).replace(/\/$/, "");

export const themeKey = "pokeailday.theme";

// Runs in <head> before paint so a saved night theme never flashes the day page.
export const themeBootScript = `try{if(localStorage.getItem("${themeKey}")==="night")document.documentElement.dataset.theme="night"}catch(e){}`;

export function noticeStorageKey(id: string) {
  return `pokeailday.notice.dismissed.${id}`;
}

export function noticeBootScript(id: string) {
  const key = JSON.stringify(noticeStorageKey(id)).replace(/</g, "\\u003c");
  return `try{if(localStorage.getItem(${key})==="1")document.documentElement.toggleAttribute("data-notice-dismissed",true)}catch(e){}`;
}
