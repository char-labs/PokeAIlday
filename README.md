<div align="center">

**한국어** · [English](README.en.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="apps/web/public/brand/logo-dark.svg">
  <img src="apps/web/public/brand/logo.svg" width="440" alt="PokeAIlday">
</picture>

**AI가 코딩하는 동안, 내 포켓몬이 뛰어다니며 자라요.**

[![최신 버전](https://img.shields.io/github/v/release/char-labs/PokeAIlday-downloads?label=%EC%B5%9C%EC%8B%A0%20%EB%B2%84%EC%A0%84&color=376c53)](https://github.com/char-labs/PokeAIlday-downloads/releases/latest)
[![macOS 14 이상](https://img.shields.io/badge/macOS-14%2B-293c36)](https://pokeailday.com/#download)
[![코드 라이선스 MIT](https://img.shields.io/badge/code-MIT-f5ce6a)](LICENSE)

**[macOS 앱 다운로드](https://github.com/char-labs/PokeAIlday-downloads/releases/latest/download/pokeAIlday.dmg)** · [홈페이지](https://pokeailday.com) · [업데이트 소식](https://github.com/char-labs/PokeAIlday-downloads/releases)

<sub>macOS 14 이상 · Apple Silicon·Intel 공용 · Windows 시험판은 [홈페이지](https://pokeailday.com/#download)에서 안내해요</sub>

<img src="https://pokeailday.com/sprites/footage/encounter-ko.png" width="480" alt="풀숲을 지켜보던 피카츄 앞에 야생 포켓몬이 나타난 게임 화면">

</div>

PokeAIlday는 AI 코딩 도구와 함께 자라는 데스크톱 포켓몬 펫이에요. 평소처럼 일하면 그 작업에 쓴 토큰이 경험치가 돼요. 가입 없이 무료로 쓰는 비공식·비영리 팬 프로젝트예요.

## 이런 걸 할 수 있어요

- **함께 일하기:** AI가 작업을 시작하면 펫이 뛰어다니고, 끝나면 쉬어요.
- **키우기:** 작업이 쌓이면 레벨이 오르고, 새 기술을 배우고, 진화해요.
- **모험하기:** 관동과 성도의 포켓몬 251마리를 만나고, 체육관과 사천왕에게 도전해요.
- **나누기:** 같은 네트워크에 있는 친구와 포켓몬을 교환하고 대전해요.
- **자랑하기:** GitHub 프로필 README에 대표 펫을 띄워요.

<div align="center">
<img src="https://pokeailday.com/sprites/footage/battle-ko.png" width="260" alt="피카츄가 야생 갸라도스와 싸우며 기술을 고르는 배틀 화면">
</div>

## 시작하기

1. [설치 파일](https://github.com/char-labs/PokeAIlday-downloads/releases/latest/download/pokeAIlday.dmg)을 열고 PokeAIlday를 응용 프로그램 폴더로 옮겨요.
2. 앱을 열고 첫 포켓몬을 골라요.
3. 평소처럼 AI 코딩 도구를 써요. 펫을 누르면 게임 화면이 열려요.

조작 방법은 [조작 가이드](docs/guides/macos-controls.md), GitHub 프로필에 펫을 올리는 방법은 [프로필 펫 가이드](docs/guides/github-profile-pet.md)에 있어요.

## 어떤 작업으로 자라나요?

| 도구 | 경험치 | 알아둘 점 |
| --- | :---: | --- |
| Claude Code · Codex | ○ | 컴퓨터에 남은 토큰 사용량으로 계산해요. Claude Desktop의 Code·Work 세션과 Codex Desktop 채팅도 포함돼요. |
| Cursor · Gemini CLI · Antigravity · GitHub Copilot CLI · OpenCode | ○ | 1.0.0부터 지원해요. Cursor는 에디터에서 한 작업만 세고, 답변 길이로 추정해요. |
| ChatGPT · Claude 채팅, 웹·클라우드 작업 | – | 컴퓨터에 토큰 기록이 남지 않아 경험치가 오르지 않아요. |

## 개인정보

- 토큰은 내 컴퓨터에서만 계산해요. AI에게 보낸 글, 답변, 코드, 도구의 원본 기록은 보내지 않아요.
- 앱을 더 낫게 만들려고 앱을 연 시점이나 레벨 변화 같은 사용 이벤트는 보내요. 보내는 항목은 [개인정보 안내](docs/operations/macos-privacy.md)에 모두 적어 두었어요.

## 개발에 참여하기

코드를 쓰기 전에 [이슈](https://github.com/char-labs/PokeAIlday/issues/new/choose)로 먼저 이야기해 주세요. 진행 방법은 [기여 가이드](CONTRIBUTING.md), 개발 환경은 [개발자 온보딩](docs/guides/developer-onboarding.md), 주제별 문서는 [문서 안내](docs/README.md)에 있어요.

| 경로 | 내용 |
| --- | --- |
| `apps/macos` | Swift·Tuist macOS 앱 |
| `apps/windows` | Rust Windows 앱(시험판) |
| `apps/web` | Next.js 홈페이지 |
| `services/api` | Kotlin·Spring 서버. 지금 앱에서는 쓰지 않아요. |
| `docs` | 규칙, 설계, 운영 문서 |

게임 그림은 비공개 저장소(`private-assets`)에 따로 있어요. 접근 권한이 없으면 서브모듈을 받을 수 없으니 `--recurse-submodules` 없이 클론해 주세요. 그림이 필요한 `make web-build`와 `make macos-test`도 권한이 있어야 실행할 수 있어요.

## 라이선스와 권리

직접 작성한 코드와 문서는 [MIT 라이선스](LICENSE)를 따라요.

포켓몬 그림, 게임 텍스트와 데이터, 이름, 상표, 몬스터볼을 바탕으로 한 [로고와 아이콘](apps/web/public/brand)은 MIT 라이선스에 포함되지 않아요. 포켓몬 관련 권리는 각 권리자에게 있어요. 글꼴을 비롯한 다른 제3자 자료도 각자의 라이선스를 따라요. 출처와 아직 확인되지 않은 권한은 [제3자 고지](THIRD_PARTY_NOTICES.md)에 적어 두었어요.

PokeAIlday는 Nintendo, Creatures Inc., GAME FREAK, The Pokémon Company와 관련이 없고 승인이나 후원을 받지 않았어요. 광고, 판매, 후원 등 어떤 방식으로도 수익을 내지 않아요.
