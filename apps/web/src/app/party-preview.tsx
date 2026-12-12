"use client";
import { useEffect, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import type { SiteCopy } from "./messages";

// Bottom transparent rows in each 80px sprite, before CSS scaling.
const spriteBottomInset: Record<string, number> = {
  "001": 22,
  "004": 19,
  "007": 20,
  "025": 14,
  "133": 18,
  "143": 7,
};

// The hero is a DS held open: the field on the top screen, picking and downloading on the touch screen.
export default function PartyPreview({
  labels,
  children,
}: {
  labels: SiteCopy["preview"];
  children: ReactNode;
}) {
  const party = labels.party;
  const [selected, setSelected] = useState(0);
  const pet = party[selected];
  const menu = labels.menu;
  const [menuOpen, setMenuOpen] = useState(false);
  const [checks, setChecks] = useState(() => menu.items.map((item) => item.checked));
  const [note, setNote] = useState<string | null>(null);
  const opener = useRef<HTMLButtonElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!menuOpen) return;
    menuRef.current?.querySelector("button")?.focus();
    const closeOutside = (event: PointerEvent) => {
      if (!menuRef.current?.contains(event.target as Node)) setMenuOpen(false);
    };
    document.addEventListener("pointerdown", closeOutside);
    return () => document.removeEventListener("pointerdown", closeOutside);
  }, [menuOpen]);

  const closeMenu = () => {
    setMenuOpen(false);
    opener.current?.focus();
  };
  const choose = (index: number) => {
    if (checks[index] !== undefined) setChecks(checks.map((c, i) => (i === index ? !c : c)));
    setNote(menu.items[index].text);
    closeMenu();
  };
  const moveFocus = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key === "Escape") return closeMenu();
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return;
    event.preventDefault();
    const items = [...event.currentTarget.querySelectorAll("button")];
    const step = event.key === "ArrowDown" ? 1 : -1;
    const next = (items.indexOf(document.activeElement as HTMLButtonElement) + step + items.length) % items.length;
    items[next].focus();
  };
  return (
    <div className="ds">
      <div className="ds-screen ds-top">
        <div className="game-title">
          <span>{labels.title}</span>
          <span>{labels.badge}</span>
        </div>
        <div
          className="game-field"
          onContextMenu={(event) => {
            event.preventDefault();
            setMenuOpen(true);
          }}
        >
          <div className="pet-label">
            <span>No. {pet.id}</span>
            <strong>{pet.name}</strong>
            <small>{pet.type}</small>
          </div>
          <div className="field-sprite">
            <img
              key={pet.id}
              src={`/sprites/${pet.id}.png`}
              width="160"
              height="160"
              style={{
                top: `calc(var(--field-sprite-size) * ${(spriteBottomInset[pet.id] ?? 0) / 80})`,
              }}
              alt={pet.name}
              fetchPriority="high"
            />
          </div>
          <button
            type="button"
            className="pet-menu-hint"
            ref={opener}
            aria-haspopup="menu"
            aria-expanded={menuOpen}
            onClick={() => setMenuOpen(true)}
          >
            {menu.hint}
          </button>
          {menuOpen && (
            <div className="pet-menu" role="menu" aria-label={menu.label} ref={menuRef} onKeyDown={moveFocus}>
              {menu.items.map((item, index) => (
                <button
                  type="button"
                  key={item.label}
                  role={checks[index] === undefined ? "menuitem" : "menuitemcheckbox"}
                  aria-checked={checks[index]}
                  className={checks[index] === undefined && checks[index - 1] !== undefined ? "pet-menu-divided" : undefined}
                  onClick={() => choose(index)}
                >
                  {item.label}
                </button>
              ))}
            </div>
          )}
        </div>
        <div className="game-dialog" aria-live="polite">
          <p>{note ?? pet.text}</p>
          <span className="dialog-more" aria-hidden="true" />
        </div>
      </div>
      <div className="ds-hinge" aria-hidden="true" />
      <div className="ds-screen ds-bottom">
        <p className="field-note">{labels.fieldNote}</p>
        <div className="party-picker" role="group" aria-label={labels.pickerLabel}>
          {party.map((p, index) => (
            <button
              type="button"
              key={p.id}
              aria-label={labels.buttonLabel.replace("{name}", p.name)}
              aria-pressed={index === selected}
              onClick={() => {
                setSelected(index);
                setNote(null);
              }}
            >
              <img src={`/sprites/${p.id}.png`} width="80" height="80" alt="" />
              <span>{p.name}</span>
            </button>
          ))}
        </div>
        {children}
      </div>
      <p className="preview-caption">{labels.caption}</p>
    </div>
  );
}
