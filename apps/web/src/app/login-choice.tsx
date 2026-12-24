"use client";

import { useEffect, useRef, useState } from "react";
import {
  appLoginURL,
  loginIntent,
  providers,
  type LoginIntent,
  type Provider,
} from "./login-options";
import type { Locale, SiteCopy } from "./messages";
import { cloudEnabled, signIn } from "./pet-cloud";
import ThemeSwitch from "./theme-switch";
import "./login-choice.css";

const apiOrigin = process.env.NEXT_PUBLIC_API_ORIGIN;

type Props = {
  locale: Locale;
  copy: SiteCopy["accountLogin"];
  themeLabel: string;
};

export default function LoginChoice({ locale, copy, themeLabel }: Props) {
  const [intent, setIntent] = useState<LoginIntent>();
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const initialized = useRef(false);
  const home = locale === "en" ? "/en/" : "/";

  useEffect(() => {
    function readRequest() {
      const request = loginIntent(location.search, location.hash);
      // Keep native attempts in memory. Reloading a link must not turn it
      // into a separate web sign-in.
      if (request.kind !== "web") {
        history.replaceState(
          { ...history.state, fromApp: true },
          "",
          location.pathname,
        );
        setIntent(request);
      } else {
        setIntent(history.state?.fromApp ? { kind: "invalid" } : request);
      }
      setFailed(false);
    }
    if (!initialized.current) {
      initialized.current = true;
      readRequest();
    }
    function resume() {
      setBusy(false);
    }
    window.addEventListener("hashchange", readRequest);
    window.addEventListener("pageshow", resume);
    return () => {
      window.removeEventListener("hashchange", readRequest);
      window.removeEventListener("pageshow", resume);
    };
  }, []);

  const linking = intent?.kind === "app" ? intent.provider : undefined;
  const available =
    intent?.kind === "app"
      ? !!appLoginURL(intent, intent.provider ?? "github", apiOrigin)
      : intent?.kind === "web" && cloudEnabled;

  function status() {
    if (!intent && !cloudEnabled && !apiOrigin) return copy.disabled;
    if (!intent || busy) return copy.loading;
    if (intent.kind === "invalid") return copy.invalid;
    if (!available) return copy.disabled;
    if (linking) return copy.link;
    return intent.kind === "app" ? copy.mac : copy.web;
  }

  async function choose(provider: Provider) {
    if (!intent || !available || busy) return;
    setBusy(true);
    setFailed(false);
    try {
      if (intent.kind === "web") await signIn(locale, provider);
      else {
        const url = appLoginURL(intent, provider, apiOrigin);
        if (!url) throw new Error("Unavailable provider");
        location.replace(url);
      }
    } catch {
      setFailed(true);
      setBusy(false);
    }
  }

  return (
    <main className="login-page">
      <div className="wrap login-inner">
        <header>
          <a href={home} className="brand">
            <img src="/sprites/poke-ball.png" width="32" height="32" alt="" />
            PokeAIlday
          </a>
          <ThemeSwitch label={themeLabel} />
        </header>
        <div className="login-field" aria-hidden="true">
          <span className="on-platform">
            <img src="/sprites/133.png" alt="" width="144" height="144" />
          </span>
        </div>
        <section className="login-window" aria-labelledby="login-title">
          <h1 id="login-title">{linking ? copy.linkTitle : copy.title}</h1>
          <p role="status">{status()}</p>
          <div className="login-actions">
            {providers
              .filter((name) => !linking || name === linking)
              .map((provider) => (
                <button
                  className="button"
                  data-provider={provider}
                  key={provider}
                  type="button"
                  disabled={!available || busy}
                  onClick={() => choose(provider)}
                >
                  <img
                    src={`/auth/${provider}.svg`}
                    width="20"
                    height="20"
                    alt=""
                  />
                  {linking
                    ? provider === "github"
                      ? copy.linkGithub
                      : copy.linkGoogle
                    : copy[provider]}
                </button>
              ))}
          </div>
          {failed && <p role="alert">{copy.failed}</p>}
          {available && <p className="login-note">{copy.separate}</p>}
        </section>
        {intent?.kind === "web" && (
          <a className="text-link" href={home + "#github-pet"}>
            ← {copy.back}
          </a>
        )}
      </div>
    </main>
  );
}
