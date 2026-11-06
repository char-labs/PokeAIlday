SHELL := /bin/sh
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

.DEFAULT_GOAL := help

.PHONY: help web-build contract-lint api-lint api-test macos-test layout-check check harness-setup

help:
	@printf '%s\n' 'PokeAIlday monorepo commands:' \
		'  make web-build     Build the static Next.js landing page' \
		'  make contract-lint Lint the OpenAPI contract' \
		'  make api-test      Run the Kotlin API test suite' \
		'  make api-lint      Check Kotlin style without modifying sources' \
		'  make macos-test    Generate and test the macOS workspace' \
		'  make layout-check  Validate monorepo boundaries' \
		'  make check         Run all non-macOS checks' \
		'  make harness-setup Enable local agent Git hooks'

harness-setup:
	sh scripts/setup-agent-harness.sh

web-build:
	pnpm --dir apps/web build

contract-lint:
	pnpm contract:lint

api-test:
	./services/api/gradlew -p services/api test

api-lint:
	./services/api/gradlew -p services/api ktlintCheck

macos-test:
	cd apps/macos && tuist generate --no-open && xcodebuild -workspace PokeAIlday.xcworkspace -scheme GameSyncClientTests -destination 'platform=macOS' test
	cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme DesktopPetWindow -destination 'platform=macOS' test
	cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme TokenUsageTracking -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme AppUpdates -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme GameNotifications -destination 'platform=macOS' test

layout-check:
	sh scripts/verify-workspace.sh && sh scripts/verify-repository-layout.sh

check: layout-check web-build contract-lint api-lint api-test
