export const siteUrl = (
  process.env.POKEAILDAY_SITE_URL ?? "https://pokeailday.com"
).replace(/\/$/, "");

export const themeKey = "pokeailday.theme";

// Runs in <head> before paint so a saved night theme never flashes the day page.
export const themeBootScript = `try{if(localStorage.getItem("${themeKey}")==="night")document.documentElement.dataset.theme="night"}catch(e){}`;
