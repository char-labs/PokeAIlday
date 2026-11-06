"use client";
import { useState } from "react";
const party = [
  {
    id: "001",
    name: "이상해씨",
    type: "풀 / 독",
    text: "서두르지 않아도 괜찮아. 오늘의 작업부터 함께 시작하자.",
  },
  {
    id: "004",
    name: "파이리",
    type: "불꽃",
    text: "작은 불씨도 계속 자라니까. 다음 작업도 같이 해볼까?",
  },
  {
    id: "007",
    name: "꼬부기",
    type: "물",
    text: "잠깐 쉬어가도 좋아. 나는 여기서 기다리고 있을게.",
  },
  {
    id: "025",
    name: "피카츄",
    type: "전기",
    text: "새로운 아이디어가 떠올랐어? 오늘도 신나게 시작하자!",
  },
  {
    id: "133",
    name: "이브이",
    type: "노말",
    text: "어떤 하루가 될지 아직 모르지만, 함께라면 기대돼.",
  },
  {
    id: "143",
    name: "잠만보",
    type: "노말",
    text: "열심히 일한 뒤엔 회복도 필요해. 조금 느긋해져도 괜찮아.",
  },
];
export default function PartyPreview() {
  const [selected, setSelected] = useState(0);
  const pet = party[selected];
  return (
    <div className="game-window">
      <div className="game-title">
        <span>동료를 만나보세요</span>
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
        <span className="field-note">함께할 모험을 상상해 보세요.</span>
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
        웹 소개용 인터랙션 · 실제 앱 화면이 아닙니다.
      </p>
    </div>
  );
}
