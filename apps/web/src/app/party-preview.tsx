"use client";
import { useState, type ReactNode } from "react";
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
  return (
    <div className="ds">
      <div className="ds-screen ds-top">
        <div className="game-title">
          <span>{labels.title}</span>
          <span>{labels.badge}</span>
        </div>
        <div className="game-field">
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
        </div>
        <div className="game-dialog" aria-live="polite">
          <p>{pet.text}</p>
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
              onClick={() => setSelected(index)}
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
