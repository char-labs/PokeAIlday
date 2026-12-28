export const providers = ["google", "github"] as const;
export type Provider = (typeof providers)[number];

export type LoginIntent =
  | { kind: "web" }
  | { kind: "app"; attempt: string; provider?: Provider }
  | { kind: "invalid" };

export function isProvider(value: unknown): value is Provider {
  return value === "google" || value === "github";
}

// No fallback to a web login on malformed or stale account-link requests.
export function loginIntent(search: string, hash: string): LoginIntent {
  if (search) return { kind: "invalid" };
  if (!hash) return { kind: "web" };
  const params = new URLSearchParams(hash.slice(1));
  const attempt = params.get("attempt");
  const provider = params.get("provider");
  if (
    !attempt ||
    !/^[A-Za-z0-9_-]{43}$/.test(attempt) ||
    (provider !== null && !isProvider(provider)) ||
    params.size !== (provider === null ? 1 : 2)
  )
    return { kind: "invalid" };
  return { kind: "app", attempt, provider: provider ?? undefined };
}

// Only the origin embedded at build time may receive a native attempt.
export function appLoginURL(
  intent: LoginIntent,
  provider: Provider,
  apiOrigin?: string,
) {
  if (
    intent.kind !== "app" ||
    !isProvider(provider) ||
    (intent.provider && intent.provider !== provider) ||
    !apiOrigin
  )
    return;
  try {
    const base = new URL(apiOrigin);
    if (
      base.protocol !== "https:" ||
      base.username ||
      base.password ||
      base.pathname !== "/" ||
      base.search ||
      base.hash
    )
      return;
    const start = new URL(`/v1/auth/${provider}/start`, base.origin);
    start.searchParams.set("attempt", intent.attempt);
    return start.href;
  } catch {
    return;
  }
}

const authorizationPaths = {
  github: "https://github.com/login/oauth/authorize",
  google: "https://accounts.google.com/o/oauth2/v2/auth",
};

export function webAuthorizationURL(
  provider: Provider,
  url: string,
  origin: string,
) {
  const destination = new URL(url);
  const params = destination.searchParams;
  if (
    !isProvider(provider) ||
    destination.username ||
    destination.password ||
    destination.hash ||
    destination.origin + destination.pathname !==
      authorizationPaths[provider] ||
    params.getAll("state").length !== 1 ||
    !params.get("state") ||
    params.getAll("redirect_uri").length !== 1 ||
    params.get("redirect_uri") !== origin + `/v1/auth/${provider}/callback`
  )
    throw new Error("Unexpected login endpoint");
  return destination.href;
}
