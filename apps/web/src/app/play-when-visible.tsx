"use client";
import { useEffect, useRef, useState, type ReactNode } from "react";

// A list whose cutscenes wait off screen and play once when it scrolls into view (see `.is-offscreen` in globals.css).
export default function PlayWhenVisible({ className, children }: { className: string; children: ReactNode }) {
  const root = useRef<HTMLOListElement>(null);
  const [offscreen, setOffscreen] = useState(true);
  useEffect(() => {
    const node = root.current;
    if (!node) return;
    const observer = new IntersectionObserver(([entry]) => setOffscreen(!entry.isIntersecting));
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  return (
    <ol ref={root} className={offscreen ? `${className} is-offscreen` : className}>
      {children}
    </ol>
  );
}
