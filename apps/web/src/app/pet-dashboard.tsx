"use client";

import "./pet-dashboard.css";
import { useEffect, useRef, useState } from "react";
import {
  cloudEnabled,
  exchange,
  loadHistory,
  loadLayout,
  saveLayout,
  openLogin,
  takeDraft,
  signOut,
  takeCallback,
  type Account,
  type BattleHistory,
} from "./pet-cloud";
import {
  alignments,
  initialLayout,
  petMarkup,
  petWidth,
  templates,
  type Layout,
} from "./pet-template";
import type { Locale, SiteCopy } from "./messages";

type Props = {
  locale: Locale;
  copy: SiteCopy["dashboard"];
  sample: React.ReactNode;
};

export default function PetDashboard({ locale, copy, sample }: Props) {
  const [open, setOpen] = useState(false);
  const [layout, setLayout] = useState<Layout>(initialLayout);
  const [savedLayout, setSavedLayout] = useState<Layout>();
  const [account, setAccount] = useState<Account>();
  const [stats, setStats] = useState<BattleHistory>();
  const [includeRecord, setIncludeRecord] = useState(false);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [preview, setPreview] = useState("");
  const [previewError, setPreviewError] = useState("");
  const [copyNotice, setCopyNotice] = useState("");
  const picker = useRef<HTMLInputElement>(null);
  const editor = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!cloudEnabled) return;
    if (location.hash === "#github-pet") {
      try {
        const draft = takeDraft();
        if (draft) {
          setLayout(draft);
          setOpen(true);
        }
      } catch {
        /* Storage is optional when using the local editor. */
      }
    }
    if (!/^#dashboard-(code|error)=/.test(location.hash)) return;
    setOpen(true);
    editor.current?.scrollIntoView({ block: "start", behavior: "instant" });
    async function resume() {
      setBusy(true);
      try {
        const callback = takeCallback();
        if (!callback) return;
        const draft = takeDraft();
        if (draft) setLayout(draft);
        if ("error" in callback) {
          setNotice(
            callback.error === "access_denied"
              ? copy.cancelled
              : copy.loginFailed,
          );
          return;
        }
        const session = await exchange(callback);
        setAccount(session);
        const [prefs, history] = await Promise.allSettled([
          loadLayout(session.token),
          loadHistory(session.token),
        ]);
        if (prefs.status === "fulfilled") {
          setSavedLayout(prefs.value);
          if (!draft) setLayout(prefs.value);
        }
        if (history.status === "fulfilled") setStats(history.value);
        if (prefs.status === "rejected" || history.status === "rejected")
          setNotice(copy.failed);
      } catch {
        setNotice(copy.failed);
      } finally {
        setBusy(false);
      }
    }
    void resume();
  }, [copy.cancelled, copy.failed, copy.loginFailed]);

  useEffect(
    () => () => {
      if (preview.startsWith("blob:")) URL.revokeObjectURL(preview);
    },
    [preview],
  );

  const record =
    stats &&
    `${copy.online} · ${stats.onlineWins}${copy.wins} ${stats.onlineLosses}${copy.losses} ${stats.onlineDraws}${copy.draws}`;
  const trainer = layout.template === "trainer";
  const heading = account?.githubLogin
    ? `@${account.githubLogin}`
    : copy.trainerTitle;
  const html = petMarkup(
    layout,
    copy.alt,
    heading,
    includeRecord ? record : undefined,
  );
  useEffect(() => setCopyNotice(""), [html]);

  function changePreview(url: string) {
    setPreviewError("");
    setPreview(url);
  }

  async function disconnect() {
    if (!account) return;
    setBusy(true);
    setAccount(undefined);
    setSavedLayout(undefined);
    setStats(undefined);
    setIncludeRecord(false);
    setNotice("");
    changePreview("");
    try {
      await signOut(account.token);
    } catch {
      setNotice(copy.logoutFailed);
    } finally {
      setBusy(false);
    }
  }

  async function save() {
    if (!account) return;
    setBusy(true);
    try {
      await saveLayout(account.token, layout);
      setSavedLayout(layout);
      setNotice(copy.saved);
    } catch {
      setNotice(copy.failed);
    } finally {
      setBusy(false);
    }
  }

  async function copyHTML() {
    try {
      await navigator.clipboard.writeText(html);
      setCopyNotice(copy.copied);
    } catch {
      setCopyNotice(copy.selectCode);
    }
  }

  return (
    <div className="pet-dashboard" ref={editor}>
      {!open && sample}
      <button
        type="button"
        className="button compact"
        aria-expanded={open}
        aria-controls="pet-editor"
        onClick={() => setOpen(!open)}
      >
        {open ? copy.close : copy.open}
      </button>
      <div id="pet-editor" hidden={!open}>
        {cloudEnabled && (
          <div className="editor-account">
            {account ? (
              <>
                <strong>
                  {account.githubLogin
                    ? `@${account.githubLogin}`
                    : copy.noGithub}
                </strong>
                {account.githubLogin && (
                  <button
                    type="button"
                    onClick={() =>
                      changePreview(
                        `https://raw.githubusercontent.com/${account.githubLogin}/${account.githubLogin}/HEAD/pokeailday-pet.gif`,
                      )
                    }
                  >
                    {copy.previewProfile}
                  </button>
                )}
                <button type="button" onClick={disconnect} disabled={busy}>
                  {copy.logout}
                </button>
              </>
            ) : (
              <>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => {
                    try {
                      openLogin(
                        locale,
                        layout === initialLayout ? undefined : layout,
                      );
                    } catch {
                      setNotice(copy.failed);
                    }
                  }}
                >
                  {copy.login}
                </button>
                <p>{copy.loginNote}</p>
              </>
            )}
            <span role="status">{busy ? copy.loading : notice}</span>
            {stats && (
              <div className="editor-history" aria-label={copy.history}>
                <strong>{copy.history}</strong>
                <span>{record}</span>
                <span>
                  {copy.rematch} · {stats.rematchWins}
                </span>
                <span>
                  {copy.league} · {stats.leagueWins}
                </span>
              </div>
            )}
          </div>
        )}
        <div className="editor-work">
          <div className="editor-tools">
            <fieldset disabled={busy}>
              <legend>{copy.template}</legend>
              {templates.map((template) => (
                <button
                  key={template}
                  type="button"
                  aria-pressed={layout.template === template}
                  onClick={() => {
                    setLayout({ ...layout, template });
                    setIncludeRecord(false);
                    setNotice("");
                  }}
                >
                  {copy[template]}
                </button>
              ))}
            </fieldset>
            <fieldset disabled={busy}>
              <legend>{copy.alignment}</legend>
              {alignments.map((alignment) => (
                <button
                  key={alignment}
                  type="button"
                  aria-pressed={layout.alignment === alignment}
                  onClick={() => {
                    setLayout({ ...layout, alignment });
                    setNotice("");
                  }}
                >
                  {copy[alignment]}
                </button>
              ))}
            </fieldset>
            {trainer && stats && (
              <div>
                <label>
                  <input
                    type="checkbox"
                    checked={includeRecord}
                    onChange={(event) => setIncludeRecord(event.target.checked)}
                  />{" "}
                  {copy.include}
                </label>
                {includeRecord && <p>{copy.staticRecord}</p>}
              </div>
            )}
            <div>
              <input
                ref={picker}
                type="file"
                hidden
                accept="image/gif"
                onChange={(event) => {
                  const file = event.target.files?.[0];
                  event.target.value = "";
                  if (!file) return;
                  if (file.type !== "image/gif" || file.size > 10_000_000) {
                    setPreviewError(copy.fileError);
                    return;
                  }
                  changePreview(URL.createObjectURL(file));
                }}
              />
              <button type="button" onClick={() => picker.current?.click()}>
                {copy.file}
              </button>
              {preview && (
                <button type="button" onClick={() => changePreview("")}>
                  {copy.reset}
                </button>
              )}
              <p>{copy.fileNote}</p>
              <span role="status">{previewError}</span>
            </div>
            {savedLayout &&
              (savedLayout.alignment !== layout.alignment ||
                savedLayout.template !== layout.template) && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => {
                    setLayout(savedLayout);
                    setIncludeRecord(false);
                    setNotice("");
                  }}
                >
                  {copy.restore}
                </button>
              )}
            {account && (
              <button
                type="button"
                className="button compact"
                disabled={busy}
                onClick={save}
              >
                {copy.save}
              </button>
            )}
          </div>
          <div className="editor-result">
            <div
              className="editor-preview"
              style={{ textAlign: layout.alignment }}
            >
              {trainer && <strong>{heading}</strong>}
              <div className="editor-scale" style={{ width: petWidth(layout) }}>
                {preview ? (
                  <img
                    src={preview}
                    referrerPolicy="no-referrer"
                    alt={copy.alt}
                    onError={() => {
                      setPreviewError(
                        preview.startsWith("blob:")
                          ? copy.fileError
                          : copy.previewError,
                      );
                      setPreview("");
                    }}
                  />
                ) : (
                  <>
                    <span className="editor-example">{copy.sample}</span>
                    {open && sample}
                  </>
                )}
              </div>
              {trainer && includeRecord && <small>{record}</small>}
            </div>
            <div className="editor-output">
              <strong>{copy.snippet}</strong>
              <span role="status">{copyNotice}</span>
              <button
                type="button"
                className="button compact"
                onClick={copyHTML}
              >
                {copy.copy}
              </button>
            </div>
            <textarea
              readOnly
              value={html}
              aria-label={copy.snippet}
              rows={trainer ? 8 : 6}
              spellCheck={false}
              onFocus={(e) => e.target.select()}
            />
            <p>{copy.apply}</p>
            <p>{copy.manual}</p>
            {account?.githubLogin && (
              <a
                target="_blank"
                rel="noreferrer"
                href={`https://github.com/${account.githubLogin}/${account.githubLogin}`}
              >
                {copy.repo}
              </a>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
