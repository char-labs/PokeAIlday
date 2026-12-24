// dev.pokeailday.com: the unlisted dev build download page, macOS and Windows (docs/operations/windows-dev-download.md).
// Both sessions deploy this Worker: read the live page first and keep the other platform's part.
const MACOS = {
  version: "0.4.5 (64)",
  url: "https://github.com/char-labs/PokeAIlday-downloads/releases/download/v0.4.5-dev.64/pokeAIlday.dmg",
};
// Set DOWNLOADS once the zips are hosted; an empty URL shows the button as not ready.
const DOWNLOADS = {
  version: "0.1.0 dev.1",
  x64: "https://github.com/char-labs/PokeAIlday-downloads/releases/download/windows-v0.1.0-dev.1/PokeAIlday-windows-x86_64.zip",
  arm64: "https://github.com/char-labs/PokeAIlday-downloads/releases/download/windows-v0.1.0-dev.1/PokeAIlday-windows-aarch64.zip",
};
// Whether the build has the debug Mixpanel token (`NO_ANALYTICS=1` leaves it out).
const ANALYTICS = false;

const page = () => `<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>PokeAIlday 개발 빌드</title>
<style>
  body { font-family: system-ui, sans-serif; max-width: 640px; margin: 48px auto; padding: 0 20px; line-height: 1.6; color: #222; }
  h1 { font-size: 1.5rem; margin-bottom: 4px; }
  .note { background: #fff6e0; border: 1px solid #f0d48a; border-radius: 8px; padding: 12px 16px; }
  .buttons { display: flex; gap: 12px; margin: 24px 0; flex-wrap: wrap; }
  .buttons a, .buttons span { padding: 12px 18px; border-radius: 8px; text-decoration: none; font-weight: 600; }
  .buttons a { background: #2b6cb0; color: #fff; }
  .buttons span { background: #e2e2e2; color: #777; }
  small { color: #666; }
</style>
</head>
<body>
<h1>PokeAIlday macOS 개발 빌드</h1>
<p><small>빌드 ${MACOS.version} · macOS 14 이상 · Apple Silicon·Intel</small></p>
<p class="note">
  정식 버전보다 먼저 써 보는 빌드예요. 설치하면 지금 쓰는 PokeAIlday를 바꾸고, 하던 모험을 그대로 이어가요.
  걱정된다면 설치하기 전에 앱에서 세이브를 백업해 주세요.
</p>
<div class="buttons">
  <a href="${MACOS.url}">macOS용 다운로드</a>
</div>
<ol>
  <li>실행 중인 PokeAIlday를 종료해 주세요.</li>
  <li>DMG를 열고 PokeAIlday를 응용 프로그램 폴더로 옮겨 주세요.</li>
</ol>
<h1>PokeAIlday Windows 개발 빌드</h1>
<p><small>${DOWNLOADS.version ? `빌드 ${DOWNLOADS.version}` : "빌드 준비 중"} · Windows 10/11</small></p>
<p class="note">
  테스트용 개발 빌드예요. 코드 서명이 없어서 처음 실행할 때 Windows SmartScreen 경고가 떠요.
  <b>추가 정보 → 실행</b>을 눌러 주세요. S 모드 PC에서는 실행되지 않아요.
  ${ANALYTICS ? "사용 기록은 개발용 분석 프로젝트로만 보내요." : "이 빌드는 사용 기록을 보내지 않아요."}
</p>
<div class="buttons">
  ${link(DOWNLOADS.x64, "일반 PC (x64)")}
  ${link(DOWNLOADS.arm64, "ARM PC (ARM64)")}
</div>
<ol>
  <li>zip을 받아 원하는 폴더에 압축을 풀어 주세요.</li>
  <li>폴더 안의 <code>pokeailday.exe</code>를 실행해 주세요. 그림 폴더는 실행 파일 옆에 그대로 둬야 해요.</li>
  <li>근처 교환·대전을 쓰면 Windows 방화벽 허용 창이 뜰 수 있어요.</li>
</ol>
</body>
</html>`;

const link = (url, label) => (url ? `<a href="${url}">${label}</a>` : `<span>${label} · 준비 중</span>`);

export default {
  async fetch(request) {
    const { pathname } = new URL(request.url);
    const headers = { "X-Robots-Tag": "noindex, nofollow", "Cache-Control": "no-cache" };
    if (pathname === "/robots.txt") {
      return new Response("User-agent: *\nDisallow: /\n", { headers: { ...headers, "Content-Type": "text/plain" } });
    }
    if (pathname !== "/") return new Response("Not found", { status: 404, headers });
    return new Response(page(), { headers: { ...headers, "Content-Type": "text/html; charset=utf-8" } });
  },
};
