import type { Locale } from "./messages";
import {
  isProvider,
  webAuthorizationURL,
  type Provider,
} from "./login-options";
import { isLayout, isLogin, type Layout } from "./pet-template";

export const cloudEnabled = process.env.NEXT_PUBLIC_CLOUD_ENABLED === "1";
const pendingLogin = "pokeailday.dashboard.pending";

const draftKey = "pokeailday.dashboard.draft";

export function openLogin(locale: Locale, draft?: Layout) {
  sessionStorage.removeItem(pendingLogin);
  if (draft) sessionStorage.setItem(draftKey, JSON.stringify(draft));
  else sessionStorage.removeItem(draftKey);
  location.assign(locale === "en" ? "/en/login/" : "/login/");
}

export function takeDraft(): Layout | undefined {
  const data = sessionStorage.getItem(draftKey);
  if (!data) return;
  sessionStorage.removeItem(draftKey);
  const draft = JSON.parse(data);
  if (isLayout(draft))
    return { template: draft.template, alignment: draft.alignment };
}

export async function signIn(locale: Locale, provider: Provider) {
  if (!cloudEnabled || !isProvider(provider)) throw new Error("Login disabled");
  const deviceId = crypto.randomUUID();
  const params = new URLSearchParams({
    deviceId,
    deviceName: "Web",
    format: "json",
    callbackUri: locale === "en" ? "web-en" : "web",
  });
  const { url } = await (
    await request(`auth/${provider}/start?${params}`, "GET")
  ).json();
  const destination = webAuthorizationURL(provider, url, location.origin);
  sessionStorage.setItem(pendingLogin, deviceId);
  location.assign(destination);
}

export function takeCallback() {
  if (!cloudEnabled) return;
  const params = new URLSearchParams(location.hash.slice(1));
  const code = params.get("dashboard-code");
  history.replaceState(history.state, "", "#github-pet");
  const pending = sessionStorage.getItem(pendingLogin);
  sessionStorage.removeItem(pendingLogin);
  if (pending && params.has("dashboard-error")) {
    return { error: params.get("dashboard-error") };
  }
  if (!pending || !code?.startsWith("web."))
    throw new Error("Missing sign-in request");
  return { code, deviceId: pending };
}

export type Account = {
  token: string;
  githubLogin?: string;
  providers: Provider[];
};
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
    referrerPolicy: "no-referrer",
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
    const { githubLogin, providers } = await (
      await request("cloud/account", "GET", token)
    ).json();
    // During a rolling upgrade the original API only returns a GitHub login.
    const linked = providers ?? (isLogin(githubLogin) ? ["github"] : []);
    if (
      !Array.isArray(linked) ||
      !linked.length ||
      !linked.every(isProvider) ||
      (linked.includes("github") ? !isLogin(githubLogin) : githubLogin != null)
    ) {
      throw new Error("Invalid account");
    }
    return { token, githubLogin: githubLogin ?? undefined, providers: linked };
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
