export type Device = { os: "mac" | "windows"; arch?: "arm" | "x86" };

type Hints = { architecture?: string; bitness?: string; wow64?: boolean };
type BrowserInfo = {
  userAgent: string;
  maxTouchPoints?: number;
  // Chromium only; Safari and Firefox leave it out.
  userAgentData?: {
    getHighEntropyValues?: (names: string[]) => Promise<Hints>;
  };
};

// Reads the visitor's OS and chip in the browser. Nothing here is stored or sent.
// An unknown chip stays undefined: every Mac says "Intel" in its user agent, so that text is never trusted.
export async function readDevice(
  browser: BrowserInfo,
  readRenderer: () => string,
): Promise<Device | undefined> {
  const agent = browser.userAgent;
  const os = /Windows NT/.test(agent)
    ? "windows"
    : // An iPad asking for the desktop site also says Macintosh; no Mac has a touch screen.
      /Macintosh/.test(agent) && !((browser.maxTouchPoints ?? 0) > 1)
      ? "mac"
      : undefined;
  if (!os) return undefined;

  const hints = await browser.userAgentData
    ?.getHighEntropyValues?.(["architecture", "bitness", "wow64"])
    .catch(() => undefined);
  if (hints?.architecture === "arm") return { os, arch: "arm" };
  if (hints?.architecture === "x86") {
    // The Windows build is 64-bit, so a 32-bit PC gets no recommendation.
    const is32Bit = hints.bitness === "32" && !hints.wow64;
    return os === "windows" && is32Bit ? { os } : { os, arch: "x86" };
  }
  if (os === "windows") return { os };

  // Firefox names the GPU; Safari answers "Apple GPU" on every Mac, which stays unknown.
  const renderer = readRenderer();
  if (/Apple M\d/.test(renderer)) return { os, arch: "arm" };
  if (/Intel|AMD|Radeon|NVIDIA|GeForce/i.test(renderer)) return { os, arch: "x86" };
  return { os };
}

export function webglRenderer(): string {
  try {
    const gl = document.createElement("canvas").getContext("webgl");
    if (!gl) return "";
    const info = gl.getExtension("WEBGL_debug_renderer_info");
    const name = String(
      gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER) ?? "",
    );
    gl.getExtension("WEBGL_lose_context")?.loseContext();
    return name;
  } catch {
    return "";
  }
}
