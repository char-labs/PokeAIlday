// Small game-screen pictures for the about route and the install guide.
// Drawn in markup over the encounter bands so they stay sharp and switch with the night theme.

function Sprite({ id, size = 80 }: { id: string; size?: number }) {
  return <img src={`/sprites/${id}.png`} width={size} height={size} alt="" />;
}

// AI at work: a terminal whose code lines keep coming.
export function WorkScene() {
  return (
    <div className="scene scene-work" aria-hidden="true">
      <div className="terminal">
        <span className="terminal-bar" />
        <span className="code-line" style={{ width: "62%" }} />
        <span className="code-line is-key" style={{ width: "44%" }} />
        <span className="code-line" style={{ width: "78%" }} />
        <span className="code-line is-ok" style={{ width: "36%" }} />
        <span className="caret" />
      </div>
    </div>
  );
}

// XP piling up: a status box with the EXP bar filling.
export function ExpScene() {
  return (
    <div className="scene scene-exp" aria-hidden="true">
      <div className="status-box">
        <span className="status-name">
          <Sprite id="025" size={40} />
          Lv.12
        </span>
        <span className="exp-bar">
          <b>EXP</b>
          <i />
        </span>
      </div>
    </div>
  );
}

// Level up: the Pokémon on its platform with the new level.
export function LevelScene() {
  return (
    <div className="scene scene-level" aria-hidden="true">
      <span className="level-tag">Lv.13</span>
      <span className="on-platform">
        <Sprite id="025" />
      </span>
    </div>
  );
}

// Step 1: the installer file.
export function DmgScene() {
  return (
    <div className="scene scene-dmg" aria-hidden="true">
      <span className="disk">
        <span className="disk-arrow" />
      </span>
      <span className="file-name">pokeAIlday.dmg</span>
    </div>
  );
}

// Step 2: drag the app into the Applications folder.
export function InstallScene() {
  return (
    <div className="scene scene-install" aria-hidden="true">
      <span className="app-tile">
        <img src="/sprites/poke-ball.png" width="60" height="60" alt="" />
      </span>
      <span className="drag-path" />
      <span className="folder" />
    </div>
  );
}

// Step 3: pick a starter.
export function StarterScene() {
  return (
    <div className="scene scene-starter" aria-hidden="true">
      {["001", "004", "007"].map((id, index) => (
        <span key={id} className={index === 1 ? "starter is-picked" : "starter"}>
          <Sprite id={id} />
        </span>
      ))}
    </div>
  );
}
