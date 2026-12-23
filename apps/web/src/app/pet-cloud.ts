import type { Locale } from "./messages";
import { isLayout, isLogin, type Layout } from "./pet-template";

export const cloudEnabled = process.env.NEXT_PUBLIC_CLOUD_ENABLED === "1";
const pendingLogin = "pokeailday.dashboard.pending";

export async function signIn(locale: Locale, draft?: Layout) {
  const deviceId = crypto.randomUUID();

  const params = new URLSearchParams({
    deviceId,
    deviceName: "Web",
    format: "json",
    callbackUri: locale === "en" ? "web-en" : "web",
  });
  // Stay on this page, including an unsaved layout, when the API is down.
  const { url } = await (
    await request(`auth/github/start?${params}`, "GET")
  ).json();
  const destination = new URL(url);
  if (
    destination.origin !== "https://github.com" ||
    destination.pathname !== "/login/oauth/authorize" ||
    !destination.searchParams.get("state") ||
    destination.searchParams.get("redirect_uri") !==
      location.origin + "/v1/auth/github/callback"
  ) {
    throw new Error("Unexpected login endpoint");
  }
  sessionStorage.setItem(pendingLogin, JSON.stringify({ deviceId, draft }));
  location.assign(destination.href);
}

export function takeCallback() {
  if (!cloudEnabled || !location.hash.startsWith("#dashboard-code=")) return;
  const code = new URLSearchParams(location.hash.slice(1)).get(
    "dashboard-code",
  );
  history.replaceState(history.state, "", "#github-pet");
  const pending = sessionStorage.getItem(pendingLogin);
  sessionStorage.removeItem(pendingLogin);
  if (!pending || !code?.startsWith("web."))
    throw new Error("Missing sign-in request");
  const { deviceId, draft } = JSON.parse(pending);
  if (typeof deviceId !== "string") throw new Error("Invalid sign-in request");
  return {
    code,
    deviceId,
    draft: isLayout(draft)
      ? { template: draft.template, alignment: draft.alignment }
      : undefined,
  };
}

export type Account = { token: string; githubLogin: string };
const recordKeys = [
  "onlineWins",
  "onlineLosses",
  "onlineDraws",
  "rematchWins",
  "leagueWins",
] as const;
export type BattleHistory = Record<(typeof recordKeys)[number], number>;

async function request(
  path: string,
  method: string,
  token?: string,
  body?: object,
) {
  const response = await fetch(`/v1/${path}`, {
    method,
    mode: "same-origin",
    credentials: "omit",
    redirect: "error",
    cache: "no-store",
    signal: AbortSignal.timeout(10000),
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(body ? { "Content-Type": "application/json" } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!response.ok) throw new Error("Dashboard unavailable");
  return response;
}

// The session token only lives in memory. A public site build never enables these calls.
export async function exchange(callback: {
  code: string;
  deviceId: string;
}): Promise<Account> {
  const { token } = await (
    await request("auth/session/exchange", "POST", undefined, callback)
  ).json();
  if (typeof token !== "string" || !token) throw new Error("Missing session");
  try {
    const { githubLogin } = await (
      await request("cloud/account", "GET", token)
    ).json();
    if (!isLogin(githubLogin)) throw new Error("Invalid GitHub login");
    return { token, githubLogin };
  } catch (error) {
    void signOut(token).catch(() => {});
    throw error;
  }
}

export function signOut(token: string) {
  return request("auth/sessions", "DELETE", token);
}

export async function loadHistory(token: string): Promise<BattleHistory> {
  const stats = await (await request("cloud/history", "GET", token)).json();
  if (
    !recordKeys.every(
      (field) => Number.isSafeInteger(stats[field]) && stats[field] >= 0,
    )
  )
    throw new Error("Invalid history");
  return stats;
}

export async function loadLayout(token: string) {
  const layout = await (await request("cloud/dashboard", "GET", token)).json();
  if (!isLayout(layout)) throw new Error("Invalid layout");
  return { template: layout.template, alignment: layout.alignment };
}

export function saveLayout(token: string, layout: Layout) {
  return request("cloud/dashboard", "PUT", token, layout);
}
