export default function HomePage() {
  return (
    <main>
      <p className="eyebrow">PokeAIlday · pre-release</p>
      <h1>AI 토큰 활동을<br />나만의 경험치로.</h1>
      <p className="summary">
        PokeAIlday는 Claude Code와 Codex CLI의 로컬 토큰 사용량을 읽어
        macOS 데스크톱 펫의 성장 경험으로 바꿉니다.
      </p>
      <p className="notice">
        현재 랜딩 페이지와 다운로드 배포는 준비 중입니다. 프롬프트, 응답,
        소스 코드, 원시 로그는 외부로 전송하지 않습니다.
      </p>
      <section className="support-notice" aria-labelledby="token-support-title">
        <h2 id="token-support-title">토큰 측정 지원 범위</h2>
        <p>
          자동 XP 반영은 Claude Code와 Codex CLI의 로컬 세션 로그만 지원합니다.
          Claude Desktop과 ChatGPT 앱의 일반 대화는 요청별 토큰을 자동 측정하지 않습니다.
        </p>
        <p>
          Claude Code·Codex CLI에서 생성되는 하위 에이전트와 병렬 세션은 각 로컬
          세션 로그를 합산합니다. 같은 로그의 이미 읽은 기록은 다시 합산하지 않습니다.
        </p>
      </section>
      <a href="https://github.com/char-labs/pokeAIlday">프로젝트 보기</a>
    </main>
  );
}
