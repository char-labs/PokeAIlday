import ProjectDescription

let project = Project(
    name: "PokeAIlday",
    packages: [
        .remote(url: "https://github.com/sparkle-project/Sparkle", requirement: .exact("2.10.1")),
        .remote(url: "https://github.com/mixpanel/mixpanel-swift", requirement: .exact("7.1.0"))
    ],
    targets: [
        .target(
            name: "PokeAIlday",
            destinations: .macOS,
            product: .app,
            bundleId: "com.pokeailday.macos",
            deploymentTargets: .macOS("14.0"),
            infoPlist: .extendingDefault(with: [
                "CFBundleVersion": .string("$(CURRENT_PROJECT_VERSION)"),
                "CFBundleShortVersionString": .string("$(MARKETING_VERSION)"),
                "CFBundleDisplayName": .string("$(POKEAILDAY_DISPLAY_NAME)"),
                "CFBundleIconFile": .string("$(POKEAILDAY_APP_ICON)"),
                "PokeAIldayUpdatesEnabled": .string("$(POKEAILDAY_UPDATES_ENABLED)"),
                "PokeAIldayUpdateArtifactHosts": .string("$(POKEAILDAY_UPDATE_ARTIFACT_HOSTS)"),
                // Some networks block pokeailday.com; the same feed files are served here too.
                "PokeAIldayUpdateFallbackHost": .string("$(POKEAILDAY_UPDATE_FALLBACK_HOST)"),
                "SUFeedURL": .string("$(POKEAILDAY_UPDATE_FEED_URL)"),
                "SUPublicEDKey": .string("$(POKEAILDAY_UPDATE_PUBLIC_KEY)"),
                "SURequireSignedFeed": .boolean(true),
                "SUVerifyUpdateBeforeExtraction": .boolean(true),
                "SUSignedFeedFailureExpirationInterval": .integer(0),
                "SUEnableAutomaticChecks": .boolean(false),
                "SUAutomaticallyUpdate": .boolean(false),
                "SUEnableSystemProfiling": .boolean(false),
                "LSApplicationCategoryType": .string("public.app-category.utilities"),
                "PokeAIldayCloudOrigin": .string("$(POKEAILDAY_CLOUD_ORIGIN)"),
                "PokeAIldayAPIBaseURL": .string("https://api.pokeailday.example"),
                // Without a server, update checks read the web's static feed; remove to use the API policy.
                "PokeAIldayReleaseFeedURL": .string("https://pokeailday.com/releases/latest.json"),
                "PokeAIldayMixpanelToken": .string("$(POKEAILDAY_MIXPANEL_TOKEN)"),
                "PokeAIldayMixpanelServerURL": .string("$(POKEAILDAY_MIXPANEL_SERVER_URL)"),
                // Empty unless an ignored xcconfig sets it; then the GitHub profile pet stays off (no requests).
                "PokeAIldayGitHubClientID": .string("$(POKEAILDAY_GITHUB_APP_CLIENT_ID)"),
                "LSUIElement": .boolean(true),
                // Nearby trade (spec 2026-11-22-local-network-trade) finds other Macs over Bonjour.
                "NSLocalNetworkUsageDescription": .string("앱 실행 중 같은 네트워크에 트레이너 이름·모습·ID를 알리고 교환과 대전 신청을 받습니다."),
                "NSBonjourServices": .array([.string("_pokeailday-trade._tcp"), .string("_pokeailday-battle._tcp")]),
                "CFBundleURLTypes": .array([
                    .dictionary([
                        "CFBundleURLName": .string("PokeAIlday GitHub Login"),
                        "CFBundleURLSchemes": .array([.string("pokeailday")])
                    ])
                ])
            ]),
            sources: ["Sources/**"],
            // The Lounge extraction stays out of the bundle; only its converted scenes ship (ASSET_SOURCES.md).
            resources: [.glob(pattern: "Resources/**", excluding: ["Resources/HGSSLoungeArtwork/**"]),
                        "Resources/HGSSLoungeArtwork/scenes/**"],
            dependencies: [
                .package(product: "Sparkle"),
                .package(product: "Mixpanel"),
                .project(target: "AppUpdates", path: "../Platform/AppUpdates"),
                .project(target: "GameNotifications", path: "../Platform/GameNotifications"),
                .project(target: "LocalTrade", path: "../Platform/LocalTrade"),
                .project(target: "GitHubProfilePet", path: "../Platform/GitHubProfilePet"),
                .project(target: "PetDomain", path: "../Domains/Pet/Domain"),
                .project(target: "PetPresentation", path: "../Domains/Pet/Presentation"),
                .project(target: "DesktopPetWindow", path: "../Platform/DesktopPetWindow"),
                .project(target: "TokenUsageTracking", path: "../Platform/TokenUsageTracking")
            ],
            settings: .settings(base: [
                "CURRENT_PROJECT_VERSION": "66", "MARKETING_VERSION": "0.4.6",
                "POKEAILDAY_UPDATES_ENABLED": "YES",
                "POKEAILDAY_UPDATE_FEED_URL": "https://pokeailday.com/releases/appcast.xml",
                "POKEAILDAY_UPDATE_PUBLIC_KEY": "C22VC7w2e+ptVZd2Qmk2IUsIyen+G/s7xEoCVU6QNig=",
                "POKEAILDAY_UPDATE_ARTIFACT_HOSTS": "github.com",
                "POKEAILDAY_UPDATE_FALLBACK_HOST": "pokeailday.vercel.app"
            ], configurations: [
                // A separate app beside the installed one (own save, settings and single-instance lock), so two can
                // trade and battle on one Mac. It never updates itself (`updateFetch` reports it up to date).
                .debug(name: .debug, settings: ["POKEAILDAY_MIXPANEL_TOKEN": "$(POKEAILDAY_MIXPANEL_TOKEN_DEBUG)",
                                                "PRODUCT_BUNDLE_IDENTIFIER": "com.pokeailday.macos.debug",
                                                "POKEAILDAY_UPDATES_ENABLED": "NO",
                                                "POKEAILDAY_DISPLAY_NAME": "PokeAIlday Debug",
                                                "POKEAILDAY_APP_ICON": "AppIcon-Debug",
                                                "CODE_SIGN_IDENTITY": "$(POKEAILDAY_DEBUG_CODE_SIGN_IDENTITY)"],
                       xcconfig: "Config/Debug.xcconfig"),
                .release(name: .release, settings: ["POKEAILDAY_MIXPANEL_TOKEN": "$(POKEAILDAY_MIXPANEL_TOKEN_RELEASE)",
                                                    "POKEAILDAY_DISPLAY_NAME": "PokeAIlday",
                                                    "POKEAILDAY_APP_ICON": "AppIcon",
                                                    // Release ships only its own icon.
                                                    "EXCLUDED_SOURCE_FILE_NAMES": "AppIcon-Debug.icns"],
                         xcconfig: "Config/Analytics.xcconfig")
            ])
        ),
        .target(
            name: "GameSyncClientTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.pokeailday.macos.sync-client-tests",
            deploymentTargets: .macOS("14.0"),
            sources: ["Sources/Cloud*.swift", "Sources/GameSyncClient.swift", "Sources/PendingPvpAction.swift", "Sources/PokemonSpriteLoader.swift", "Sources/GameSyncPayloads.swift", "Sources/JSONValue.swift", "Sources/Keychain.swift", "Sources/LocalSaveKey.swift", "Sources/TokenUsageStore*.swift", "Sources/OnlineGameSession*.swift", "Sources/AnalyticsEvent.swift", "Sources/AnalyticsRecorder.swift", "Sources/DisabledAnalyticsRecorder.swift", "Sources/AnalyticsTransition.swift", "Sources/AnalyticsDisplayTracker.swift", "Sources/AnalyticsValueLabel.swift", "Sources/AppUpdateAnalytics.swift", "Sources/LoginItem.swift", "Sources/AnalyticsClockCheck.swift", "Sources/CrashDiagnosticAnalytics.swift", "Sources/GitHubPetCoordinator.swift", "Sources/SavePanelAboveGame.swift", "Tests/**"],
            dependencies: [
                .project(target: "TokenUsageTracking", path: "../Platform/TokenUsageTracking"),
                .project(target: "GameNotifications", path: "../Platform/GameNotifications"),
                .project(target: "LocalTrade", path: "../Platform/LocalTrade"),
                .project(target: "AppUpdates", path: "../Platform/AppUpdates"),
                .project(target: "PetDomain", path: "../Domains/Pet/Domain"),
                .project(target: "PetPresentation", path: "../Domains/Pet/Presentation"),
                .project(target: "GitHubProfilePet", path: "../Platform/GitHubProfilePet")
            ]
        )
    ]
)
