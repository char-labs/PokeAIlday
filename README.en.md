<div align="center">

[한국어](README.md) · **English**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="apps/web/public/brand/logo-dark.svg">
  <img src="apps/web/public/brand/logo.svg" width="440" alt="PokeAIlday">
</picture>

**While your AI codes, your Pokémon runs around and grows.**

[![Latest version](https://img.shields.io/github/v/release/char-labs/PokeAIlday-downloads?label=latest&color=376c53)](https://github.com/char-labs/PokeAIlday-downloads/releases/latest)
[![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-293c36)](https://pokeailday.com/en/#download)
[![Code license: MIT](https://img.shields.io/badge/code-MIT-f5ce6a)](LICENSE)

**[Download for macOS](https://github.com/char-labs/PokeAIlday-downloads/releases/latest/download/pokeAIlday.dmg)** · [Website](https://pokeailday.com/en/) · [Release notes](https://github.com/char-labs/PokeAIlday-downloads/releases)

<sub>macOS 14 or later · Apple Silicon and Intel · See the [website](https://pokeailday.com/en/#download) for the Windows beta</sub>

<img src="https://pokeailday.com/sprites/footage/encounter-en.png" width="480" alt="Game screen: a wild Pokémon appears before Pikachu, who was watching the grass">

</div>

PokeAIlday is a desktop Pokémon pet that grows with your AI coding tools. Work as usual, and the tokens those tools use become XP. It is a free, unofficial, non-profit fan project with no sign-up.

## What you can do

- **Work together:** Your pet runs around while the AI works and rests when the task is done.
- **Raise it:** As work adds up, your Pokémon levels up, learns moves and evolves.
- **Go on an adventure:** Meet 251 Pokémon from Kanto and Johto, and challenge the Gyms and the Elite Four.
- **Play with friends:** Trade and battle with people on the same network.
- **Show it off:** Put your lead Pokémon on your GitHub profile README.

<div align="center">
<img src="https://pokeailday.com/sprites/footage/battle-en.png" width="260" alt="Battle screen: Pikachu choosing a move against a wild Gyarados">
</div>

## Get started

1. Open the [installer](https://github.com/char-labs/PokeAIlday-downloads/releases/latest/download/pokeAIlday.dmg) and drag PokeAIlday to your Applications folder.
2. Open the app and choose your first Pokémon.
3. Use your AI coding tools as usual. Click your pet to open the game.

See the [controls guide](docs/guides/macos-controls.md) and the [profile pet guide](docs/guides/github-profile-pet.md) (both in Korean) for details.

## What earns XP?

| Tool | XP | Good to know |
| --- | :---: | --- |
| Claude Code · Codex | Yes | Based on the token usage recorded on your computer. Code and Work sessions in Claude Desktop and chats in Codex Desktop count too. |
| Cursor · Gemini CLI · Antigravity · GitHub Copilot CLI · OpenCode | Yes | From version 1.0.0. Cursor counts work done in the editor, estimated from the length of its answers. |
| ChatGPT and Claude chats, web and cloud tasks | No | They leave no token record on your computer. |

## Privacy

- Tokens are counted on your computer. Your prompts, the AI's answers, your code and the tools' raw logs are never sent.
- To improve the app, it sends usage events such as when you open it and level changes. The [privacy notice](docs/operations/macos-privacy.md) (in Korean) lists everything it sends.

## Contributing

Please open an [issue](https://github.com/char-labs/PokeAIlday/issues/new/choose) before writing code. The [contributing guide](CONTRIBUTING.md), [developer onboarding](docs/guides/developer-onboarding.md) and [documentation index](docs/README.md) are mostly in Korean.

| Path | Contents |
| --- | --- |
| `apps/macos` | macOS app (Swift, Tuist) |
| `apps/windows` | Windows app, in beta (Rust) |
| `apps/web` | Website (Next.js) |
| `services/api` | Server (Kotlin, Spring). The current app does not use it. |
| `docs` | Rules, design and operations |

Game artwork lives in a separate private repository (`private-assets`). Without access you cannot fetch that submodule, so clone without `--recurse-submodules`. `make web-build` and `make macos-test` need the artwork and only run with access.

## License and rights

Original code and documentation are available under the [MIT License](LICENSE).

Pokémon artwork, game text and data, names, trademarks and the Poké Ball-based [logo and icon](apps/web/public/brand) are not covered by the MIT License. All Pokémon rights belong to their respective owners. Fonts and other third-party materials keep their own licenses. See the [third-party notices](THIRD_PARTY_NOTICES.md) for sources and unresolved permissions.

PokeAIlday is not affiliated with, endorsed or sponsored by Nintendo, Creatures Inc., GAME FREAK or The Pokémon Company. It earns no money from ads, sales, donations or anything else.
