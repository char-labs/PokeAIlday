# pokeAIlday

An unofficial, non-commercial macOS Pokémon fan pet for Claude and GPT token activity.

The app reads only local token-count fields from Claude Code and Codex CLI
session logs. It does not upload, store, or display prompt/response content.

## Progression behavior

Pet progression state is stored locally. A pending evolution is restored after
relaunch. Choosing **Not now** keeps the current species and skips repeated
evolution prompts for the rest of the recovered level-up batch; the next new
level-up batch offers the evolution again. A declined evolution does not grant
the evolved species' level-up move.

The current domain rule set includes the requested example: Charmeleon can
evolve into Charizard at level 36, and accepting that evolution learns Wing
Attack. Token-to-experience conversion is intentionally not set yet, so no
arbitrary XP rate is applied.

## Structure

- `Projects/App`: composition root and macOS app target.
- `Projects/Domains/Pet/Domain`: pure pet model and future experience/evolution rules.
- `Projects/Domains/Pet/Presentation`: SwiftUI view code for the pet.
- `Projects/Platform/DesktopPetWindow`: AppKit floating-window implementation.
- `Projects/App/Resources/Assets`: add only the user-selected asset files here.

## Development

```zsh
tuist generate
xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build
open PokeAIlday.xcworkspace
```

## Tests

```zsh
xcodebuild -workspace PokePet.xcworkspace -scheme PetDomain -destination 'platform=macOS' test
```

## Development DMG

```zsh
scripts/build-dmg.sh
```

The generated `build/pokeAIlday.dmg` is unsigned and unnotarized. Do not distribute it publicly until it is signed and notarized with the project owner's Apple Developer credentials.
