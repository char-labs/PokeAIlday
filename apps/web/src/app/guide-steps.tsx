"use client";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { DownloadCutscene, InstallCutscene, StarterCutscene } from "./cutscenes";

type Step = { title: string; body?: string; action?: ReactNode };

const scenes = [DownloadCutscene, InstallCutscene, StarterCutscene];
const autoplayMs = 6400;

// The install guide as a game screen and its command menu: the cursor picks a step and the screen acts it out.
// It plays through the three steps once when first seen; any hover, focus or click hands control to the visitor.
export default function GuideSteps({ steps }: { steps: Step[] }) {
  const [active, setActive] = useState(0);
  const root = useRef<HTMLDivElement>(null);
  const autoplay = useRef<number | undefined>(undefined);
  const started = useRef(false);
  const [offscreen, setOffscreen] = useState(true);

  useEffect(() => {
    const node = root.current;
    if (!node || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const observer = new IntersectionObserver(
      ([entry]) => {
        // The cutscene loops only while the guide is on screen.
        setOffscreen(!entry.isIntersecting);
        if (!entry.isIntersecting || started.current) return;
        started.current = true;
        autoplay.current = window.setInterval(() => {
          setActive((step) => {
            if (step + 1 >= steps.length - 1) window.clearInterval(autoplay.current);
            return Math.min(step + 1, steps.length - 1);
          });
        }, autoplayMs);
      },
      { threshold: 0.5 },
    );
    observer.observe(node);
    return () => {
      observer.disconnect();
      window.clearInterval(autoplay.current);
    };
  }, [steps.length]);

  const pick = (index: number) => {
    window.clearInterval(autoplay.current);
    setActive(index);
  };
  const Scene = scenes[active];

  return (
    <div className="guide-console" ref={root}>
      <div className={offscreen ? "guide-stage is-offscreen" : "guide-stage"}>
        <Scene key={active} />
      </div>
      <ol className="guide-menu">
        {steps.map((step, index) => (
          <li
            key={step.title}
            className={index === active ? "is-active" : undefined}
            // pointermove, not pointerenter: scrolling under a resting mouse must not switch the step.
            onPointerMove={(event) => event.pointerType === "mouse" && index !== active && pick(index)}
          >
            <h3>
              <button
                type="button"
                aria-current={index === active ? "step" : undefined}
                onClick={() => pick(index)}
                onFocus={() => pick(index)}
              >
                {step.title}
              </button>
            </h3>
            {step.body && <p>{step.body}</p>}
            {step.action}
          </li>
        ))}
      </ol>
    </div>
  );
}
