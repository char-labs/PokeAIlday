"use client";
import { useState } from "react";
const party = [
  {
    id: "001",
    name: "이상해씨",
    type: "풀 / 독",
    text: "가끔씩 숲을 보는 건 어때?",
  },
  {
    id: "004",
    name: "파이리",
    type: "불꽃",
    text: "오늘도 불태워볼까?",
  },
  {
    id: "007",
    name: "꼬부기",
    type: "물",
    text: "세수 한 번 하고 다시 작업해보자!",
  },
  {
    id: "025",
    name: "피카츄",
    type: "전기",
    text: "새로운 아이디어가 떠올랐어? 번개처럼 움직여보자!",
  },
  {
    id: "133",
    name: "이브이",
    type: "노말",
    text: "오늘도 진화할 준비되었지?\n어떤 진화를 할 지 궁금해!",
  },
  {
    id: "143",
    name: "잠만보",
    type: "노말",
    text: "빌드 끝나면 깨워줘…",
  },
];
export default function PartyPreview() {
  const [selected, setSelected] = useState(0);
  const pet = party[selected];
  return (
    <div className="game-window">
      <div className="game-title">
        <span>포켓몬을 만나보세요</span>
        <span>WEB PREVIEW</span>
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
        <span className="field-note">아래에서 포켓몬을 골라보세요.</span>
      </div>
      <div className="game-dialog" aria-live="polite">
        <p>{pet.text}</p>
        <span aria-hidden="true">▼</span>
      </div>
      <div className="party-picker" aria-label="미리 볼 포켓몬 선택">
        {party.map((p, index) => (
          <button
            type="button"
            key={p.id}
            aria-label={`${p.name} 미리보기`}
            aria-pressed={index === selected}
            onClick={() => setSelected(index)}
          >
            <img src={`/sprites/${p.id}.png`} width="80" height="80" alt="" />
            <span>{p.name}</span>
          </button>
        ))}
      </div>
      <p className="preview-caption">
        포켓몬을 골라보는 웹 미리보기예요. 실제 앱 화면은 아니에요.
      </p>
    </div>
  );
}
