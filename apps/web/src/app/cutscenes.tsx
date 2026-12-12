// The page's cutscenes: pixel art drawn on a small grid (192×112 in the guide, 160×72 on the about route),
// played frame by frame with CSS steps().
// Every animated part rests on its finished picture, so reduced motion (which turns animation off) still reads.
// Colours come from the page tokens, so the night theme repaints the art with the page.
import type { CSSProperties, ReactNode } from "react";

const palette: Record<string, string> = {
  k: "var(--ink)",
  w: "var(--panel)",
  y: "var(--gold)",
};

// Pixel art written as rows of characters; each horizontal run becomes one rect.
function Grid({ rows, x, y }: { rows: string[]; x: number; y: number }) {
  const rects = [];
  for (const [j, row] of rows.entries()) {
    for (let i = 0; i < row.length; ) {
      const c = row[i];
      let n = 1;
      while (row[i + n] === c) n++;
      if (c !== ".") {
        rects.push(<rect key={`${i}-${j}`} x={x + i} y={y + j} width={n} height={1} fill={palette[c]} />);
      }
      i += n;
    }
  }
  return <>{rects}</>;
}

const pointer = [
  "k.......",
  "kk......",
  "kwk.....",
  "kwwk....",
  "kwwwk...",
  "kwwwwk..",
  "kwwwwwk.",
  "kwwwwwwk",
  "kwwwkkkk",
  "kwkwk...",
  "kk.kwk..",
  "k...kk..",
];

const menuCursor = ["kkkkkkkkk", "kyyyyyyyk", ".kyyyyyk.", "..kyyyk..", "...kyk...", "....k...."];

const rightArrow = [
  "..........k....",
  "..........kk...",
  "..........kkk..",
  "kkkkkkkkkkkkkk.",
  "kkkkkkkkkkkkkkk",
  "kkkkkkkkkkkkkk.",
  "..........kkk..",
  "..........kk...",
  "..........k....",
];

// The token: a faceted gold gem with an ink rim and a white glint, read as "something you earn".
const gem = ["...k...", "..kyk..", ".kwyyk.", "kwyyyyk", ".kyyyk.", "..kyk..", "...k..."];

// A gem with a short fading trail behind it; `trail` points back along the flight.
function Gem({ x, y, trail }: { x: number; y: number; trail: "left" | "up" }) {
  const [dx, dy] = trail === "left" ? [-1, 0] : [0, -1];
  return (
    <>
      <g className="cut-gem-body">
        <rect x={x + 2 + dx * 5} y={y + 2 + dy * 5} width={3} height={3} fill="var(--gold)" opacity={0.55} />
        <rect x={x + 3 + dx * 9} y={y + 3 + dy * 9} width={1} height={1} fill="var(--gold)" opacity={0.35} />
        <Grid rows={gem} x={x} y={y} />
      </g>
      {/* On landing the gem gives way to four sparks that fly apart without scaling, so edges stay crisp. */}
      {[
        [-5, -5],
        [5, -5],
        [5, 5],
        [-5, 5],
      ].map(([px, py], index) => (
        <g key={index} className="cut-gem-pop" style={{ "--dx": `${px}px`, "--dy": `${py}px` } as CSSProperties}>
          <rect x={x + 3} y={y + 2} width={1} height={3} fill="var(--gold)" />
          <rect x={x + 2} y={y + 3} width={3} height={1} fill="var(--gold)" />
        </g>
      ))}
    </>
  );
}

const downArrow = ["..www..", "..www..", "..www..", "wwwwwww", ".wwwww.", "..www..", "...w..."];

function Stage({ name, wide, children }: { name: string; wide?: boolean; children: ReactNode }) {
  return (
    <svg
      className={`cutscene cutscene-${name}`}
      viewBox={wide ? "0 0 160 72" : "0 0 192 112"}
      shapeRendering="crispEdges"
      preserveAspectRatio="xMidYMid meet"
      aria-hidden="true"
    >
      {children}
    </svg>
  );
}

// A desktop window: hard 2px shadow, ink frame, cream body and a title bar with three lights.
function Window({ x, y, w, h, title }: { x: number; y: number; w: number; h: number; title?: string }) {
  return (
    <g>
      <rect x={x + 2} y={y + 2} width={w} height={h} fill="var(--ink)" />
      <rect x={x} y={y} width={w} height={h} fill="var(--ink)" />
      <rect x={x + 1} y={y + 1} width={w - 2} height={h - 2} fill="var(--panel)" />
      <rect x={x + 1} y={y + 1} width={w - 2} height={8} fill="var(--soon)" />
      <rect x={x + 1} y={y + 9} width={w - 2} height={1} fill="var(--ink)" />
      <rect x={x + 4} y={y + 4} width={3} height={3} fill="var(--alert)" />
      <rect x={x + 9} y={y + 4} width={3} height={3} fill="var(--gold)" />
      <rect x={x + 14} y={y + 4} width={3} height={3} fill="var(--accent)" />
      {title && (
        <text x={x + w / 2} y={y + 7.5} className="cutscene-text" textAnchor="middle">
          {title}
        </text>
      )}
    </g>
  );
}

function Pixels({ src, x, y, size }: { src: string; x: number; y: number; size: number }) {
  return <image href={src} x={x} y={y} width={size} height={size} className="cutscene-sprite" />;
}

function Platform({ x, y, w }: { x: number; y: number; w: number }) {
  const h = (w * 40) / 128;
  return (
    <>
      <image href="/scene/platform-day.svg" x={x} y={y} width={w} height={h} className="cutscene-sprite plat-day" />
      <image href="/scene/platform-night.svg" x={x} y={y} width={w} height={h} className="cutscene-sprite plat-night" />
    </>
  );
}

// Step 1: the cursor presses the page's DMG button and a Poké Ball drops into the Dock beside the items.
export function DownloadCutscene() {
  return (
    <Stage name="download">
      <Window x={30} y={6} w={132} h={72} />
      <rect x={44} y={19} width={104} height={10} fill="var(--ink)" />
      <rect x={45} y={20} width={102} height={8} fill="var(--panel)" />
      <text x={96} y={26.5} className="cutscene-text" textAnchor="middle">
        pokeailday.com
      </text>
      <Platform x={40} y={56} w={50} />
      <Pixels src="/sprites/025.png" x={45} y={31} size={40} />
      <g className="cut-button">
        <rect x={98} y={46} width={50} height={16} fill="var(--ink)" />
        <rect x={96} y={44} width={50} height={16} fill="var(--ink)" />
        <rect x={97} y={45} width={48} height={14} fill="var(--accent)" />
        <Grid rows={downArrow} x={103} y={48} />
        <text x={126} y={55.5} className="cutscene-text cutscene-text-light" textAnchor="middle">
          DMG
        </text>
      </g>
      <rect x={54} y={90} width={84} height={20} fill="var(--ink)" />
      <rect x={55} y={91} width={82} height={18} fill="var(--panel)" />
      <Pixels src="/sprites/potion.png" x={58} y={92} size={16} />
      <Pixels src="/sprites/great-ball.png" x={77} y={92} size={16} />
      <Pixels src="/sprites/ultra-ball.png" x={96} y={92} size={16} />
      {/* Horizontal drift and vertical fall on separate groups, so the drop draws a parabola. */}
      <g className="cut-disk">
        <g className="cut-disk-y">
          <g className="cut-disk-land">
            <Pixels src="/sprites/poke-ball.png" x={115} y={92} size={16} />
          </g>
        </g>
      </g>
      <g className="cut-loading">
        <rect x={116} y={105} width={14} height={3} fill="var(--ink)" />
        <rect className="cut-progress" x={117} y={106} width={12} height={1} fill="var(--accent)" />
      </g>
      <g className="cut-pointer">
        <Grid rows={pointer} x={128} y={52} />
      </g>
    </Stage>
  );
}

function AppTile({ x, y }: { x: number; y: number }) {
  return (
    <g>
      <rect x={x} y={y} width={32} height={32} rx={5} fill="var(--ink)" />
      <rect x={x + 1} y={y + 1} width={30} height={30} rx={4} fill="var(--panel)" />
      <Pixels src="/sprites/poke-ball.png" x={x + 1} y={y + 1} size={30} />
    </g>
  );
}

// Step 2: the installer window; the cursor drags the app onto Applications and the folder lights up.
export function InstallCutscene() {
  return (
    <Stage name="install">
      <Window x={20} y={8} w={152} h={90} title="PokeAIlday" />
      <AppTile x={38} y={40} />
      <g className="cut-arrow">
        <Grid rows={rightArrow} x={88} y={51} />
      </g>
      <g className="cut-folder">
        <rect x={120} y={39} width={16} height={6} fill="var(--ink)" />
        <rect x={121} y={40} width={14} height={5} fill="#6fa8dc" />
        <rect x={120} y={43} width={36} height={30} fill="var(--ink)" />
        <rect x={121} y={44} width={34} height={28} fill="#6fa8dc" />
        <rect x={129} y={51} width={18} height={14} fill="#2f5f8a" />
        <rect x={131} y={53} width={14} height={10} fill="#6fa8dc" />
        <rect className="cut-folder-lit" x={121} y={44} width={34} height={28} fill="var(--panel)" />
      </g>
      {[
        [114, 33],
        [160, 37],
        [112, 76],
        [158, 78],
      ].map(([x, y], index) => (
        <g key={index} className={`cut-sparkle cut-sparkle-${index}`}>
          <rect x={x + 1} y={y} width={1} height={3} fill="var(--gold)" />
          <rect x={x} y={y + 1} width={3} height={1} fill="var(--gold)" />
        </g>
      ))}
      <g className="cut-drag">
        <g className="cut-ghost">
          <AppTile x={38} y={40} />
        </g>
        <g className="cut-grab">
          <Grid rows={pointer} x={56} y={58} />
        </g>
      </g>
    </Stage>
  );
}

function Ball({ x, y, className }: { x: number; y: number; className?: string }) {
  return (
    <g className={className}>
      <ellipse cx={x + 10} cy={y + 19} rx={8} ry={2} fill="var(--ink)" opacity={0.25} />
      <Pixels src="/sprites/poke-ball.png" x={x} y={y} size={20} />
    </g>
  );
}

// Step 3: the menu cursor looks over three Poké Balls, the middle one shakes, flashes and out comes Charmander.
export function StarterCutscene() {
  return (
    <Stage name="starter">
      <Platform x={36} y={60} w={120} />
      <Ball x={18} y={76} />
      <Ball x={154} y={76} />
      <Ball x={86} y={68} className="cut-ball" />
      <g className="cut-starter">
        <Pixels src="/sprites/004.png" x={64} y={35} size={64} />
      </g>
      <g className="cut-alert">
        <rect x={104} y={28} width={11} height={14} fill="var(--ink)" />
        <rect x={105} y={29} width={9} height={12} fill="var(--panel)" />
        <rect x={108} y={31} width={3} height={5} fill="var(--alert)" />
        <rect x={108} y={37} width={3} height={2} fill="var(--alert)" />
      </g>
      <g className="cut-cursor">
        <g className="cut-cursor-bob">
          <Grid rows={menuCursor} x={92} y={58} />
        </g>
      </g>
      <rect className="cut-flash" x={0} y={0} width={192} height={112} fill="#fff" />
    </Stage>
  );
}

// About route, 1: the terminal types, and token sparks fly to the pet, which runs while the AI works.
export function WorkCutscene() {
  const lines = [
    { y: 25, w: 62, fill: "#c8dea5" },
    { y: 31, w: 44, fill: "var(--gold)" },
    { y: 37, w: 70, fill: "#c8dea5" },
    { y: 43, w: 36, fill: "#7fd0c4" },
  ];
  return (
    <Stage name="work" wide>
      <rect x={10} y={8} width={98} height={56} fill="var(--ink)" />
      <rect x={8} y={6} width={98} height={56} fill="var(--ink)" />
      <rect x={9} y={7} width={96} height={8} fill="var(--soon)" />
      <rect x={12} y={10} width={3} height={3} fill="var(--alert)" />
      <rect x={17} y={10} width={3} height={3} fill="var(--gold)" />
      <rect x={22} y={10} width={3} height={3} fill="var(--accent)" />
      <rect x={9} y={16} width={96} height={45} fill="#1d2a25" />
      <rect x={14} y={19} width={2} height={1} fill="var(--gold)" />
      <rect x={15} y={20} width={2} height={1} fill="var(--gold)" />
      <rect x={14} y={21} width={2} height={1} fill="var(--gold)" />
      {lines.map((line, index) => (
        <rect
          key={line.y}
          className={`cut-line cut-line-${index}`}
          x={20}
          y={line.y - 6}
          width={line.w}
          height={2}
          fill={line.fill}
        />
      ))}
      <rect className="cut-caret" x={20} y={44} width={4} height={4} fill="var(--panel)" />
      <g className="cut-runner">
        <Pixels src="/sprites/025.png" x={114} y={26} size={36} />
      </g>
      {[0, 1, 2].map((index) => (
        <g key={index} className={`cut-token cut-token-${index}`}>
          <g className="cut-token-y">
            <Gem x={98} y={27} trail="left" />
          </g>
        </g>
      ))}
      <rect x={118} y={60} width={28} height={2} fill="var(--ink)" opacity={0.25} />
    </Stage>
  );
}

// About route, 2: sparks land in the EXP bar, which fills in steps, and the gain floats up.
export function ExpCutscene() {
  return (
    <Stage name="exp" wide>
      <rect x={16} y={10} width={128} height={52} fill="var(--ink)" />
      <rect x={18} y={12} width={124} height={48} fill="var(--panel)" />
      <rect x={20} y={14} width={120} height={44} fill="var(--ink)" />
      <rect x={21} y={15} width={118} height={42} fill="var(--panel)" />
      <Pixels src="/sprites/025.png" x={24} y={14} size={26} />
      <text x={54} y={31} className="cutscene-text cutscene-text-big">
        Lv.12
      </text>
      <text x={27} y={48} className="cutscene-text cutscene-text-accent">
        EXP
      </text>
      <rect x={44} y={42} width={88} height={8} fill="var(--ink)" />
      <rect x={45} y={43} width={86} height={6} fill="#e4e4d0" />
      <rect className="cut-exp-fill" x={45} y={43} width={78} height={6} fill="#58a8e0" />
      {/* Each gem drops onto the point the bar is about to fill to. */}
      {[87, 103, 120].map((x, index) => (
        <g key={index} className={`cut-orb cut-orb-${index}`}>
          <g className="cut-orb-y">
            <Gem x={x} y={40} trail="up" />
          </g>
        </g>
      ))}
      <text x={112} y={30} className="cutscene-text cutscene-text-accent cut-gain">
        +128
      </text>
    </Stage>
  );
}

const burst = [
  [0, -1],
  [1, -1],
  [1, 0],
  [1, 1],
  [0, 1],
  [-1, 1],
  [-1, 0],
  [-1, -1],
];

// About route, 3: a burst of light, the pet hops on its platform and the level tag turns over to 13.
export function LevelCutscene() {
  return (
    <Stage name="level" wide>
      <Platform x={40} y={42} w={80} />
      <g className="cut-hop">
        <Pixels src="/sprites/025.png" x={56} y={19} size={48} />
      </g>
      <g className="cut-burst">
        {burst.map(([dx, dy]) => (
          <rect key={`${dx}${dy}`} x={78 + dx * 26} y={36 + dy * 18} width={4} height={4} fill="var(--gold)" />
        ))}
      </g>
      <g className="cut-tag">
        {/* The tag turns over like a card; its label swaps while it is edge-on. */}
        <rect x={118} y={6} width={34} height={14} fill="var(--ink)" />
        <rect x={119} y={7} width={32} height={12} fill="var(--gold)" />
        <text x={135} y={16} className="cutscene-text cutscene-text-tag cut-tag-old" textAnchor="middle">
          Lv.12
        </text>
        <text x={135} y={16} className="cutscene-text cutscene-text-tag cut-tag-new" textAnchor="middle">
          Lv.13
        </text>
      </g>
    </Stage>
  );
}
