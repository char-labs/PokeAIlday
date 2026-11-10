"use client";
import { useState } from "react";
import type { SiteCopy } from "./messages";

export default function PartyPreview({
  labels,
}: {
  labels: SiteCopy["preview"];
}) {
  const party = labels.party;
  const [selected, setSelected] = useState(0);
  const pet = party[selected];
  return (
    <div className="game-window">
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
            width="240"
            height="240"
            alt={pet.name}
          />
        </div>
        <span className="field-note">{labels.fieldNote}</span>
      </div>
      <div className="game-dialog" aria-live="polite">
        <p>{pet.text}</p>
        <span aria-hidden="true">▼</span>
      </div>
      <div className="party-picker" aria-label={labels.pickerLabel}>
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
      <p className="preview-caption">{labels.caption}</p>
    </div>
  );
}
