SHELL := /bin/sh
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

.DEFAULT_GOAL := help

.PHONY: help windows-check windows-build windows-dev-dist windows-dist web-build contract-lint api-lint api-test api-load-test api-load-constrained api-load-k6 macos-test macos-release-verify macos-audit-en ui-check web-footage web-deploy layout-check check harness-setup harness-sync claude-setup

help:
	@printf '%s\n' 'PokeAIlday monorepo commands:' \
		'  make web-build     Build the static Next.js landing page' \
		'  make contract-lint Lint the OpenAPI contract' \
		'  make api-test      Run the Kotlin API test suite' \
		'  make api-load-test Run isolated 1000-player PvP HTTP load test' \
		'  make api-load-constrained Run ARM 2 CPU / 12 GiB simulation' \
		'  make api-load-k6   Run the same isolated environment using k6' \
		'  make api-lint      Check Kotlin style without modifying sources' \
		'  make macos-test    Generate and test the macOS workspace' \
		'  make macos-release-verify    Check signed macOS release artifacts and Finder replacement' \
		'  make macos-audit-en Render audited macOS screens in English for overflow review' \
		'  make windows-check Test the Windows core and lint it for the host and the Windows target' \
		'  make windows-build Cross-build the Windows ARM exe into apps/windows/dist for a VM (cargo-xwin)' \
		'  make ui-check      Run render and geometry tests for changed macOS UI files' \
		'  make web-footage   Draw the website game clips offscreen with the app screens' \
		'  make web-deploy    Build the web locally and deploy it to Vercel production (owner only)' \
		'  make layout-check  Validate monorepo boundaries' \
		'  make check         Run all non-macOS checks' \
		'  make harness-setup Enable local agent Git hooks' \
		'  make harness-sync  Link the Obsidian PokeAIlday/ harness for Claude Code and Codex (rerun after rule edits)' \
		'  make claude-setup  Link shared skills and the Obsidian harness for Claude Code and Codex'

claude-setup:
	sh scripts/setup-claude-context.sh

harness-sync:
	python3 scripts/link-harness.py

harness-setup:
	sh scripts/setup-agent-harness.sh

web-build:
	pnpm --dir apps/web build

ifneq ($(wildcard scripts/prepare-private-assets.py),)
.PHONY: private-assets
private-assets:
	python3 scripts/prepare-private-assets.py

web-build macos-test: private-assets
endif

contract-lint:
	pnpm contract:lint

api-test:
	./services/api/gradlew -p services/api test

api-load-test:
	PVP_LOAD_TEST=true ./services/api/gradlew -p services/api test --tests '*PvpLoadTest'

api-load-constrained:
	python3 scripts/load/run-constrained.py

api-load-k6:
	PVP_LOAD_DRIVER=k6 python3 scripts/load/run-constrained.py

api-lint:
	./services/api/gradlew -p services/api ktlintCheck

macos-test:
ifneq ($(wildcard PUBLIC-SOURCE.json),)
	zsh apps/macos/scripts/build-dmg.sh --public-preview
	cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' -derivedDataPath build/DerivedData test
else
	cd apps/macos && tuist generate --no-open && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' -only-testing:PetPresentationTests/HGSSClonePictureSnapshotTests -only-testing:PetPresentationTests/HGSSMovePaletteTracksTests test
	cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme GameSyncClientTests -destination 'platform=macOS' test
	cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme DesktopPetWindow -destination 'platform=macOS' test
	cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme TokenUsageTracking -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme AppUpdates -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme GameNotifications -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme GitHubProfilePet -destination 'platform=macOS' test

endif

windows-check:
	cd apps/windows && cargo test && cargo clippy --all-targets -- -D warnings && cargo clippy --target x86_64-pc-windows-msvc --all-targets -- -D warnings

# Run dist/pokeailday.exe in a Windows ARM VM through a shared folder; see apps/windows/README.md.
windows-build:
	python3 apps/windows/scripts/make-icon.py
	cd apps/windows && cargo xwin build --release --target aarch64-pc-windows-msvc
	mkdir -p apps/windows/dist
	cp apps/windows/target/aarch64-pc-windows-msvc/release/pokeailday.exe apps/windows/scripts/soak.ps1 apps/windows/target/icon/app.ico apps/windows/dist/
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/PokemonSprites/ apps/windows/dist/PokemonSprites/
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/PokemonMenuIcons/ apps/windows/dist/PokemonMenuIcons/
	mkdir -p apps/windows/dist/Fonts apps/windows/dist/HGSSTrainerCardArtwork
	cp apps/macos/Projects/App/Resources/Fonts/Galmuri11.ttf apps/macos/Projects/App/Resources/Fonts/Galmuri11-Bold.ttf apps/macos/Projects/App/Resources/Fonts/Galmuri9.ttf apps/macos/Projects/App/Resources/Fonts/Galmuri-LICENSE.txt apps/windows/dist/Fonts/
	$(foreach d,HGSSPokemonEntry HGSSBattlefieldArtwork HGSSBattlePartyArtwork HGSSPictureEffects HGSSPokemonPictureMetadata HGSSEvolutionArtwork HGSSMoveRelearnerArtwork HGSSMoveEffects HGSSBattleBackgrounds HGSSMoveSprites HGSSNativeWindowArtwork HGSSLoungeArtwork HGSSShopArtwork HGSSBoxArtwork HGSSTradeArtwork HGSSEggArtwork,rsync -a --delete private-assets/apps/macos/Projects/App/Resources/$(d)/ apps/windows/dist/$(d)/;)
	cp private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/intro-male.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/intro-female.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/lower-background.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/card-front-0.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/card-back-0.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/card-trainer-male.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/card-trainer-female.png private-assets/apps/macos/Projects/App/Resources/HGSSTrainerCardArtwork/badge-case-johto-kanto.png apps/windows/dist/HGSSTrainerCardArtwork/
	cp private-assets/apps/macos/Projects/App/Resources/HGSSMovePresentationFlags.json apps/windows/dist/
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/HGSSNamingArtwork/ apps/windows/dist/HGSSNamingArtwork/
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/HGSSFieldWindowArtwork/ apps/windows/dist/HGSSFieldWindowArtwork/
	mkdir -p apps/windows/dist/MenuUIIcons
	cp $(foreach i,pokemon battle bag lounge account options,private-assets/apps/macos/Projects/App/Resources/MenuUIIcons/hgss-menu-$(i).png) apps/windows/dist/MenuUIIcons/
	cp private-assets/apps/macos/Projects/App/Resources/MenuUIIcons/gym-badge-*.png private-assets/apps/macos/Projects/App/Resources/MenuUIIcons/hgss-menu-badge-*.png apps/windows/dist/MenuUIIcons/
	cp private-assets/apps/macos/Projects/App/Resources/MenuUIIcons/hgss-field-exclamation.png apps/windows/dist/MenuUIIcons/
	mkdir -p apps/windows/dist/TrainerSprites
	cp private-assets/apps/macos/Projects/App/Resources/TrainerSprites/*.png apps/windows/dist/TrainerSprites/
	# Every leader, Elite Four, rival and Red picture and the manifest (Johto included).
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/HGSSGymLeaderArtwork/ apps/windows/dist/HGSSGymLeaderArtwork/
	mkdir -p apps/windows/dist/CaptureBalls apps/windows/dist/HGSSTrainerBackArtwork
	cp private-assets/apps/macos/Projects/App/Resources/CaptureBalls/capture-*.png apps/windows/dist/CaptureBalls/
	cp private-assets/apps/macos/Projects/App/Resources/HGSSTrainerBackArtwork/trainer-back-*.png apps/windows/dist/HGSSTrainerBackArtwork/
	mkdir -p apps/windows/dist/PartyUI
	cp private-assets/apps/macos/Projects/App/Resources/PartyUI/party-*.png apps/windows/dist/PartyUI/
	mkdir -p apps/windows/dist/HGSSBoxArtwork
	rsync -a --delete --exclude '*.json' private-assets/apps/macos/Projects/App/Resources/HGSSSummaryArtwork/ apps/windows/dist/HGSSSummaryArtwork/
	cp private-assets/apps/macos/Projects/App/Resources/HGSSBoxArtwork/pc-button.png private-assets/apps/macos/Projects/App/Resources/HGSSBoxArtwork/pc-type-*.png apps/windows/dist/HGSSBoxArtwork/
	cp private-assets/apps/macos/Projects/App/Resources/HGSSBoxArtwork/pc-hand-open.png apps/windows/dist/HGSSBoxArtwork/
	# The starter case plates are lossless WebP; the app decodes them with image-webp.
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/StarterBriefcaseArtwork/ apps/windows/dist/StarterBriefcaseArtwork/
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/HGSSBagArtwork/ apps/windows/dist/HGSSBagArtwork/
	rsync -a --delete private-assets/apps/macos/Projects/App/Resources/ItemSprites/ apps/windows/dist/ItemSprites/

# Standalone executables for the dev download page (x64 and ARM64), built with the debug Mixpanel token; see docs/operations/windows-dev-download.md.
windows-dev-dist: windows-build
	@test -n "$$POKEAILDAY_MIXPANEL_TOKEN_DEBUG" || test -n "$(NO_ANALYTICS)" || { echo "windows-dev-dist: set POKEAILDAY_MIXPANEL_TOKEN_DEBUG, or NO_ANALYTICS=1 for a build that records nothing" >&2; exit 1; }
	@test -n "$$POKEAILDAY_GITHUB_APP_CLIENT_ID" || echo "windows-dev-dist: no POKEAILDAY_GITHUB_APP_CLIENT_ID, so the GitHub profile pet can only save its GIF" >&2
	rm -rf apps/windows/target/dev-download && mkdir -p apps/windows/target/dev-download
	python3 apps/windows/scripts/bundle.py
	set -e; cd apps/windows; for t in x86_64 aarch64; do \
		cargo xwin build --features bundled --profile dev-dist --target $$t-pc-windows-msvc --config "target.'cfg(all(windows, target_env = \"msvc\"))'.rustflags=['--remap-path-prefix=$$HOME=~']"; \
		! grep -qaF "$$HOME" target/$$t-pc-windows-msvc/dev-dist/pokeailday.exe || { echo "windows-dev-dist: the exe names this computer's home folder" >&2; exit 1; }; \
		d=target/dev-download/$$t; mkdir -p $$d; \
		cp target/$$t-pc-windows-msvc/dev-dist/pokeailday.exe $$d/; \
		(cd $$d && shasum -a 256 pokeailday.exe > pokeailday.exe.sha256); \
	done
	ls -la apps/windows/target/dev-download/*/*.exe

# Release executables for the GitHub release: the release profile, so analytics is production. The two values come from the
# environment and are never printed; both must be set. See docs/operations/windows-dev-download.md.
windows-dist: windows-build
	@test -n "$$POKEAILDAY_MIXPANEL_TOKEN_RELEASE" && test -n "$$POKEAILDAY_GITHUB_APP_CLIENT_ID" || { echo "windows-dist: set POKEAILDAY_MIXPANEL_TOKEN_RELEASE and POKEAILDAY_GITHUB_APP_CLIENT_ID" >&2; exit 1; }
	@python3 -c 'import hashlib, os, sys; sys.path.insert(0, "scripts"); from release_analytics import PROJECT_TOKEN_SHA256 as pin; sys.exit(hashlib.sha256(os.environ["POKEAILDAY_MIXPANEL_TOKEN_RELEASE"].encode()).hexdigest() != pin and "windows-dist: not the production Mixpanel project")'
	rm -rf apps/windows/target/release-download && mkdir -p apps/windows/target/release-download
	python3 apps/windows/scripts/bundle.py
	@set -e; cd apps/windows; d=target/release-download; for t in x86_64 aarch64; do \
		cargo xwin build --features bundled --release --target $$t-pc-windows-msvc --config "target.'cfg(all(windows, target_env = \"msvc\"))'.rustflags=['--remap-path-prefix=$$HOME=~']"; \
		exe=target/$$t-pc-windows-msvc/release/pokeailday.exe; \
		! grep -qaF "$$HOME" $$exe || { echo "windows-dist: the exe names this computer's home folder" >&2; exit 1; }; \
		for v in "$$POKEAILDAY_MIXPANEL_TOKEN_RELEASE" "$$POKEAILDAY_GITHUB_APP_CLIENT_ID"; do \
			grep -qaF "$$v" $$exe || { echo "windows-dist: the exe lacks a release value" >&2; exit 1; }; done; \
		case $$t in x86_64) name=pokeailday-x64.exe;; *) name=pokeailday-arm64.exe;; esac; \
		cp $$exe $$d/$$name; (cd $$d && shasum -a 256 $$name > $$name.sha256); \
	done
	ls -la apps/windows/target/release-download/*.exe

macos-release-verify:
	python3 scripts/verify-macos-release-pair.py "$(PREVIOUS_DMG)" "$(PREVIOUS_MANIFEST)" "$(CANDIDATE_DMG)" "$(CANDIDATE_MANIFEST)" "$(CANDIDATE_APPCAST)" $(if $(filter 1,$(STYLED_DMG)),--styled-dmg)

# Renders every audited screen in English to docs/generated/hgss-audit-en/ for overflow review against the Korean captures.
macos-audit-en:
	cd apps/macos && tuist generate --no-open && TEST_RUNNER_POKEAILDAY_RENDER_LANGUAGE=en xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' test || true
	@ls docs/generated/hgss-audit-en | wc -l

ui-check:
	python3 scripts/ui-check.py

# Draws the website's game clips offscreen with the app's own screens (WebFootageTests) and installs them for the web build.
web-footage:
	cd apps/macos && tuist generate --no-open && TEST_RUNNER_POKEAILDAY_WEB_FOOTAGE=1 xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' -only-testing:PetPresentationTests/WebFootageTests test
	mkdir -p apps/web/public/sprites/footage
	cp docs/generated/web-footage/*.mp4 docs/generated/web-footage/*.png apps/web/public/sprites/footage/

web-deploy:
	sh scripts/web-deploy.sh

layout-check:
	sh scripts/verify-workspace.sh && sh scripts/verify-repository-layout.sh
	python3 scripts/verify-doc-links.py
	python3 scripts/check-design-tokens.py

check: layout-check web-build contract-lint api-lint api-test
