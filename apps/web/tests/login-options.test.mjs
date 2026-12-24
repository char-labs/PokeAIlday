import assert from "node:assert/strict";
import test from "node:test";
import {
  appLoginURL,
  loginIntent,
  webAuthorizationURL,
} from "../src/app/login-options.ts";

const id = "x".repeat(41) + "-_";
const attempt = "#attempt=" + id;
const origin = "https://api.example.test";

test("browser sign-in and a native attempt never share a destination", () => {
  assert.equal(loginIntent("", "").kind, "web");
  assert.equal(appLoginURL(loginIntent("", ""), "google", origin), undefined);
  const app = loginIntent("", attempt);
  for (const provider of ["github", "google"]) {
    assert.equal(
      appLoginURL(app, provider, origin),
      origin + "/v1/auth/" + provider + "/start?attempt=" + id,
    );
  }
  const link = loginIntent("", attempt + "&provider=github");
  assert.equal(appLoginURL(link, "google", origin), undefined);
  assert.equal(
    appLoginURL(link, "github", origin),
    origin + "/v1/auth/github/start?attempt=" + id,
  );
});

test("invalid fragments, duplicate fields and untrusted destinations fail closed", () => {
  for (const hash of [
    "#provider=github",
    attempt.slice(0, -1),
    attempt + "x",
    attempt + "&provider=other",
    attempt + "&attempt=" + id,
    attempt + "&provider=github&provider=google",
    attempt + "&next=https://example.org",
    "#attempt=" + "/".repeat(43),
  ]) {
    assert.equal(loginIntent("", hash).kind, "invalid");
  }
  assert.equal(loginIntent("?attempt=" + id, "").kind, "invalid");
  for (const invalid of [
    undefined,
    "http://api.example.test",
    "https://example.org/path",
    origin + "?next=/",
    "https://user@example.org",
    origin + "#x",
    "/v1",
  ]) {
    assert.equal(
      appLoginURL(loginIntent("", attempt), "github", invalid),
      undefined,
    );
  }
});

test("each dashboard authorization URL belongs to its provider with a same-origin callback", () => {
  for (const [provider, endpoint] of [
    ["github", "https://github.com/login/oauth/authorize"],
    ["google", "https://accounts.google.com/o/oauth2/v2/auth"],
  ]) {
    const callback = origin + "/v1/auth/" + provider + "/callback";
    const url =
      endpoint + "?state=opaque&redirect_uri=" + encodeURIComponent(callback);
    assert.equal(webAuthorizationURL(provider, url, origin), url);
    assert.throws(() =>
      webAuthorizationURL(provider, url, "https://other.test"),
    );
    assert.throws(() =>
      webAuthorizationURL(provider, url + "&redirect_uri=" + callback, origin),
    );
    assert.throws(() =>
      webAuthorizationURL(provider, url.replace("state=", "next="), origin),
    );
    assert.throws(() =>
      webAuthorizationURL(
        provider,
        url.replace("https://", "https://other.test/"),
        origin,
      ),
    );
    assert.throws(() =>
      webAuthorizationURL(
        provider === "google" ? "github" : "google",
        url,
        origin,
      ),
    );
  }
});
