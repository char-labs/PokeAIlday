"use client";
import { useEffect, useRef, useState } from "react";
import { messages, type Locale } from "./messages";

export type Clip = keyof (typeof messages)["ko"]["footage"];

// Drawn sizes, so the page keeps its place before a clip loads. The rest are one 512×384 screen.
const sizes: Partial<Record<Clip, [number, number]>> = {
  battle: [512, 768],
  bag: [399, 324],
  pet: [399, 324],
  lounge: [399, 324],
};

// A clip drawn by the app's own screens (`make web-footage`). It downloads and plays only while in view; reduced motion
// keeps the still until the visitor presses play, and a visitor's pause is kept while scrolling.
export default function Footage({ clip, locale }: { clip: Clip; locale: Locale }) {
  const copy = messages[locale];
  const video = useRef<HTMLVideoElement>(null);
  const held = useRef(false);
  const [playing, setPlaying] = useState(false);
  useEffect(() => {
    const node = video.current;
    if (!node) return;
    node.muted = true;
    held.current = matchMedia("(prefers-reduced-motion: reduce)").matches;
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) node.pause();
        else if (!held.current) node.play().catch(() => {});
      },
      { threshold: 0.35 },
    );
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  function toggle() {
    const node = video.current;
    if (!node) return;
    held.current = !node.paused;
    if (node.paused) node.play().catch(() => {});
    else node.pause();
  }
  const [width, height] = sizes[clip] ?? [512, 384];
  const source = `/sprites/footage/${clip}-${locale}`;
  return (
    <div className="footage">
      <video
        ref={video}
        src={`${source}.mp4`}
        poster={`${source}.png`}
        width={width}
        height={height}
        aria-label={copy.footage[clip]}
        muted
        loop
        playsInline
        preload="none"
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
      />
      <button type="button" onClick={toggle}>
        <svg width="12" height="12" viewBox="0 0 6 6" shapeRendering="crispEdges" aria-hidden="true">
          <path d={playing ? "M0 0h2v6H0zM4 0h2v6H4z" : "M1 0h1v1h1v1h1v1h1v1H4v1H3v1H2v0H1z"} fill="currentColor" />
        </svg>
        {playing ? copy.footagePause : copy.footagePlay}
      </button>
    </div>
  );
}
