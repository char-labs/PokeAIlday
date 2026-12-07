import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";
import { messages, type Locale } from "./messages";

// Build-time share images. Artwork comes from public/sprites, so the internal build
// uses its restored sprites and the public source uses its generated replacements.
const PUBLIC = join(process.cwd(), "public");
const PALETTE = { paper: "#f4f1dd", ink: "#293c36", green: "#376c53", field: "#c8dea5" };
const PARTY = ["001", "004", "007", "025", "133", "143"];

export const shareImageSize = { width: 1200, height: 630 };

type Sprite = { src: string; width: number; height: number };

async function sprite(name: string): Promise<Sprite> {
  const png = await readFile(join(PUBLIC, "sprites", `${name}.png`));
  // IHDR width/height follow the 8-byte signature and the chunk header.
  return { src: `data:image/png;base64,${png.toString("base64")}`, width: png.readUInt32BE(16), height: png.readUInt32BE(20) };
}

/**
 * Satori drops CSS image-rendering on <img>; resvg honours it on SVG images, keeping pixels sharp.
 * Call as a function: satori loses the props of function components that return <svg>.
 */
function pixelSprite(sprite: Sprite, size: number, key?: string, zoom = 1) {
  const width = sprite.width / zoom;
  const height = sprite.height / zoom;
  const viewBox = `${(sprite.width - width) / 2} ${(sprite.height - height) / 2} ${width} ${height}`;
  return (
    <svg key={key} width={size} height={size} viewBox={viewBox}>
      <image href={sprite.src} width={sprite.width} height={sprite.height} imageRendering="optimizeSpeed" />
    </svg>
  );
}

async function galmuri(file: string) {
  return readFile(join(PUBLIC, "fonts", file));
}

export function shareImageAlt(locale: Locale) {
  const copy = messages[locale];
  return `PokeAIlday — ${copy.heroTitle} ${copy.heroAccent}`;
}

export async function renderShareImage(locale: Locale) {
  const copy = messages[locale];
  const [party, ball, regular, bold] = await Promise.all([
    Promise.all(PARTY.map(sprite)),
    sprite("poke-ball"),
    galmuri("Galmuri11.ttf"),
    galmuri("Galmuri11-Bold.ttf"),
  ]);
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          background: PALETTE.paper,
          color: PALETTE.ink,
          fontFamily: "Galmuri11",
          padding: 48,
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: 20 }}>
          {pixelSprite(ball, 60)}
          <div style={{ fontSize: 44, fontWeight: 700, color: PALETTE.green }}>PokeAIlday</div>
          <div
            style={{
              marginLeft: "auto",
              padding: "6px 14px",
              fontSize: 22,
              border: `3px solid ${PALETTE.ink}`,
              background: "#ffffff",
            }}
          >
            {copy.platformNote}
          </div>
        </div>
        <div
          style={{
            display: "flex",
            marginTop: 32,
            padding: 5,
            border: `4px solid ${PALETTE.ink}`,
            background: "#ffffff",
            boxShadow: `6px 6px 0 ${PALETTE.ink}`,
          }}
        >
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            flexGrow: 1,
            padding: "24px 32px",
            border: `3px solid ${PALETTE.ink}`,
          }}
        >
          <div style={{ fontSize: 62, fontWeight: 700, lineHeight: 1.2 }}>{copy.heroTitle}</div>
          <div style={{ fontSize: 62, fontWeight: 700, lineHeight: 1.2, color: PALETTE.green }}>
            {copy.heroAccent}
          </div>
          <div style={{ fontSize: 24, marginTop: 16 }}>{copy.description}</div>
        </div>
        </div>
        <div
          style={{
            display: "flex",
            justifyContent: "space-between",
            alignItems: "flex-end",
            marginTop: "auto",
            padding: "0 24px",
            height: 150,
            background: PALETTE.field,
            borderTop: `4px solid ${PALETTE.ink}`,
          }}
        >
          {party.map((entry, index) => pixelSprite(entry, 160, PARTY[index]))}
        </div>
      </div>
    ),
    {
      ...shareImageSize,
      fonts: [
        { name: "Galmuri11", data: regular, weight: 400, style: "normal" },
        { name: "Galmuri11", data: bold, weight: 700, style: "normal" },
      ],
    },
  );
}

// Item sprites keep transparent margins; this zoom fills the icon without clipping the ball.
const ICON_ZOOM = 1.3;

/** App icon: the Poké Ball item sprite, nearest-neighbour scaled. Apple icons need an opaque background. */
export async function renderIcon(size: number, { opaque = false } = {}) {
  const ball = await sprite("poke-ball");
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          background: opaque ? PALETTE.paper : "transparent",
        }}
      >
        {pixelSprite(ball, size, undefined, ICON_ZOOM)}
      </div>
    ),
    { width: size, height: size },
  );
}
