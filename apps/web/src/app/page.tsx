export default function HomePage() {
  return (
    <main>
      <p className="eyebrow">PokeAIlday · pre-release</p>
      <h1>AI와 함께 작업하면<br />펫도 함께 자라요.</h1>
      <p className="summary">
        PokeAIlday는 AI와 함께하는 작업에 반응하고 성장하는 macOS 데스크톱 펫입니다.
        CLI 토큰 활동과 Desktop 앱 동행 활동으로 포켓몬을 키워 보세요.
      </p>
      <p className="notice">
        현재 랜딩 페이지와 다운로드 배포는 준비 중입니다. 프롬프트, 응답,
        소스 코드, 원시 로그는 외부로 전송하지 않습니다.
      </p>
      <section className="support-notice" aria-labelledby="token-support-title">
        <h2 id="token-support-title">활동과 성장 지원 범위</h2>
        <p>
          Claude Code와 Codex CLI는 로컬 세션 로그의 토큰 활동을 XP에 반영합니다.
          Claude Desktop과 ChatGPT 앱의 일반 대화는 요청별 토큰을 자동 측정하지 않습니다.
          대신 로그인·온라인 상태에서 앱 활성과 유휴 여부를 확인해 제한된 동행 XP를 지급합니다.
          앱을 켜놓기만 한 시간은 계속 보상하지 않으며, 실제 답변 생성 여부를 감지하는 기능은 아닙니다.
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
