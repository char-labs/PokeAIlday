import DownloadMenu from "./download-menu";
import PartyPreview from "./party-preview";
const repository = "https://github.com/char-labs/pokeAIlday";

function Mark() {
  return <img src="/sprites/poke-ball.png" width="32" height="32" alt="" />;
}

export default function HomePage() {
  return (
    <>
      <a className="skip" href="#main">
        본문으로 건너뛰기
      </a>
      <header className="site-header wrap">
        <a className="brand" href="/" aria-label="PokeAIlday 홈">
          <Mark />
          <span>PokeAIlday</span>
        </a>
        <nav aria-label="주 메뉴">
          <a href="#about">서비스 소개</a>
          <a href="#guide">사용 가이드</a>
          <a href="#faq">FAQ</a>
        </nav>
        <DownloadMenu />
      </header>
      <main id="main">
        <section className="hero wrap" aria-labelledby="hero-title">
          <div className="hero-copy">
            <h1 id="hero-title">
              코딩하는 동안,
              <br />
              우리의 모험도
              <br />
              <span>계속된다.</span>
            </h1>
            <p>
              익숙한 터미널 옆에, 반가운 포켓몬 한 마리.
              <br />
              AI와 함께 작업하고 데스크톱 위 동료를 키워보세요.
            </p>
            <div className="hero-actions">
              <a className="text-link" href="#guide">
                사용 가이드 보기 →
              </a>
            </div>
            <p className="hero-note">
              Claude Code · Codex CLI
              <br />
              Desktop 앱 동행 활동도 지원합니다.
            </p>
            <div className="inventory" aria-label="모험의 아이템">
              <span>가방 속 작은 준비물</span>
              {[
                "poke-ball",
                "great-ball",
                "ultra-ball",
                "potion",
                "super-potion",
                "full-heal",
              ].map((name, i) => (
                <img
                  key={name}
                  src={`/sprites/${name}.png`}
                  width="48"
                  height="48"
                  alt={
                    [
                      "몬스터볼",
                      "슈퍼볼",
                      "하이퍼볼",
                      "상처약",
                      "좋은상처약",
                      "만병통치제",
                    ][i]
                  }
                />
              ))}
            </div>
          </div>
          <PartyPreview />
        </section>
        <div className="route-strip">
          <div className="wrap">
            <span>작업을 시작한다.</span>
            <span>경험치를 쌓는다.</span>
            <span>함께 성장한다.</span>
            <a href="#about">모험 안내 ↓</a>
          </div>
        </div>

        <section className="section wrap about" id="about">
          <div>
            <h2>
              작업하던 그 자리에서,
              <br />
              조금씩 더 멀리.
            </h2>
            <p>
              새로운 할 일을 만들 필요 없어요. 평소 쓰는 AI 도구의 활동이 동료와
              함께하는 시간으로 이어집니다.
            </p>
          </div>
          <div className="editorial">
            <article>
              <h3>
                <img
                  className="section-item"
                  src="/sprites/great-ball.png"
                  width="40"
                  height="40"
                  alt=""
                />
                코딩의 흔적이 성장으로
              </h3>
              <p>
                Claude Code와 Codex CLI의 로컬 세션 로그에서 토큰 활동을 읽고
                XP에 반영합니다. 하위 에이전트와 병렬 세션의 활동도 합산하며,
                이미 읽은 기록은 다시 세지 않습니다.
              </p>
            </article>
            <article>
              <h3>
                <img
                  className="section-item"
                  src="/sprites/potion.png"
                  width="40"
                  height="40"
                  alt=""
                />
                대화하는 시간에도 함께
              </h3>
              <p>
                Claude Desktop과 ChatGPT 앱에서는 앱 활성·유휴 상태를 바탕으로
                제한된 동행 XP를 받습니다. 앱을 켜놓기만 한 시간은 계속 보상하지
                않습니다.
              </p>
            </article>
            <article>
              <h3>원본 대화는 Mac 안에</h3>
              <p>
                프롬프트, 응답, 소스 코드와 원시 CLI 로그는 업로드하지 않습니다.
                계정에 연결하면 게임 상태와 활동 크레딧을 동기화합니다.
              </p>
            </article>
          </div>
        </section>

        <section className="support section wrap" id="support">
          <h2>어떤 활동이 반영되나요?</h2>
          <div
            className="support-table"
            role="region"
            aria-label="도구별 지원 범위"
            tabIndex={0}
          >
            <table>
              <thead>
                <tr>
                  <th scope="col">사용하는 도구</th>
                  <th scope="col">성장의 기준</th>
                  <th scope="col">알아둘 점</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <th scope="row">Claude Code · Codex CLI</th>
                  <td data-label="성장의 기준">로컬 토큰 활동</td>
                  <td data-label="알아둘 점">세션 로그의 활동을 XP로 반영</td>
                </tr>
                <tr>
                  <th scope="row">Claude Desktop · ChatGPT</th>
                  <td data-label="성장의 기준">앱 활성·유휴 기반 동행 활동</td>
                  <td data-label="알아둘 점">
                    로그인·온라인 필요. 요청별 토큰과 실제 답변 생성 여부는
                    감지하지 않음
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section className="section wrap guide" id="guide">
          <div>
            <h2>
              첫 모험은
              <br />
              설치부터.
            </h2>
            <p>
              터미널에 새 명령을 외울 필요 없이.
              <br />
              Mac에 앱을 설치하고 시작하세요.
            </p>
            <a className="text-link" href="#download">
              배포 상태 확인 ↗
            </a>
          </div>
          <ol>
            <li>
              <span>01</span>
              <div>
                <h3>DMG 받기</h3>
                <p>
                  아래 다운로드 영역에서 공개 배포 상태를 확인하세요. 릴리스가
                  준비되면 설치 파일과 버전 정보를 제공합니다.
                </p>
              </div>
            </li>
            <li>
              <span>02</span>
              <div>
                <h3>Applications로 이동</h3>
                <p>DMG를 열고 PokeAIlday를 응용 프로그램 폴더로 옮깁니다.</p>
              </div>
            </li>
            <li>
              <span>03</span>
              <div>
                <h3>앱을 열고, 평소처럼 작업하기</h3>
                <p>
                  앱의 연결 안내를 따라 설정하세요. 계정 연결은 게임 상태
                  동기화에 사용되며 Desktop 동행 활동에는 로그인과 온라인 상태가
                  필요합니다.
                </p>
              </div>
            </li>
          </ol>
        </section>

        <section className="section wrap faq" id="faq">
          <h2>시작하기 전에.</h2>
          <div>
            {[
              [
                "Claude Desktop과 ChatGPT의 토큰도 측정하나요?",
                "일반 대화의 요청별 토큰은 자동 측정하지 않습니다. 앱 활성·유휴 상태에 따른 제한된 동행 XP를 지원하며, 실제 답변 생성 여부를 감지하는 기능은 아닙니다.",
              ],
              [
                "코드나 대화 내용이 서버로 전송되나요?",
                "프롬프트, 응답, 소스 코드, 원시 CLI 로그는 업로드하지 않습니다. 계정과 게임 상태, 활동 크레딧 동기화는 별도로 이루어집니다.",
              ],
              [
                "지금 바로 설치할 수 있나요?",
                "현재 이 페이지의 공개 DMG 다운로드는 준비 중입니다. 검증된 공개 릴리스가 준비되면 다운로드 링크와 버전, 지원 macOS 및 체크섬을 안내합니다.",
              ],
              [
                "공식 서비스인가요?",
                "PokeAIlday는 비공식·비상업 팬 프로젝트입니다. 관련 상표와 저작권은 각 권리자에게 귀속됩니다.",
              ],
            ].map(([question, answer]) => (
              <details key={question}>
                <summary>
                  {question}
                  <span aria-hidden="true">+</span>
                </summary>
                <p>{answer}</p>
              </details>
            ))}
          </div>
        </section>

        <section className="download" id="download">
          <div className="wrap download-inner">
            <div>
              <h2>
                다음 작업엔,
                <br />
                작은 동료와 함께.
              </h2>
              <p>
                macOS 공개 DMG를 준비하고 있습니다.
                <br />
                배포 소식과 개발 현황은 GitHub에서 확인하세요.
              </p>
            </div>
            <div className="download-action">
              <span className="release-status">공개 다운로드 준비 중</span>
              <a className="button" href={repository}>
                GitHub에서 개발 현황 보기 <span aria-hidden="true">↗</span>
              </a>
              <p>설치 파일과 지원 버전은 공개 릴리스 시 안내합니다.</p>
            </div>
          </div>
        </section>
      </main>
      <footer className="wrap">
        <a className="brand" href="/">
          <Mark />
          <span>PokeAIlday</span>
        </a>
        <p>
          비공식·비상업 팬 프로젝트.
          <br />
          관련 상표와 저작권은 각 권리자에게 귀속됩니다.
        </p>
        <a href={repository}>GitHub ↗</a>
      </footer>
    </>
  );
}
