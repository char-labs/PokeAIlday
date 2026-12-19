import ProjectDescription

let project = Project(
    name: "PetPresentation",
    targets: [
        .target(
            name: "PetPresentation",
            destinations: .macOS,
            product: .staticFramework,
            bundleId: "com.pokeailday.macos.pet-presentation",
            deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"],
            dependencies: [
                .project(target: "PetDomain", path: "../Domain")
            ],
            // The HGSS scenes are composited in software every frame. Unoptimized, one stat-stage
            // frame took about 300 ms (11 ms with -O), so Debug builds optimize this module too.
            settings: .settings(configurations: [
                .debug(name: .debug, settings: ["SWIFT_OPTIMIZATION_LEVEL": "-O"]),
                .release(name: .release),
            ])
        ),
        .target(
            name: "PetPresentationTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.pokeailday.macos.pet-presentation-tests",
            deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"],
            resources: ["../../../App/Resources/HGSSPokemonEntry/**", "../../../App/Resources/CaptureBalls/**", "../../../App/Resources/TrainerSprites/**", "../../../App/Resources/Fonts/**", "../../../App/Resources/ItemSprites/**", "../../../App/Resources/BattleSprites/**", "../../../App/Resources/MenuUIIcons/**", "../../../App/Resources/HGSSFieldArtwork/**", "../../../App/Resources/PartyUI/**", "../../../App/Resources/PokemonMenuIcons/menu-1.png",
                        "../../../App/Resources/BattleAnimationCatalog.json", "../../../App/Resources/HGSSMoveEffects/**", "../../../App/Resources/HGSSMoveSprites/**", "../../../App/Resources/HGSSMoveTiming.json", "../../../App/Resources/HGSSBattleBackgrounds/**", "../../../App/Resources/HGSSSummaryArtwork/**", "../../../App/Resources/HGSSBoxArtwork/**", "../../../App/Resources/HGSSShopArtwork/**", "../../../App/Resources/HGSSBattlePartyArtwork/**", "../../../App/Resources/HGSSBagArtwork/**", "../../../App/Resources/HGSSMoveRelearnerArtwork/**", "../../../App/Resources/HGSSNamingArtwork/**", "../../../App/Resources/HGSSTrainerCardArtwork/**", "../../../App/Resources/HGSSTrainerBackArtwork/**", "../../../App/Resources/HGSSGymLeaderArtwork/**", "../../../App/Resources/HGSSTradeArtwork/**", "../../../App/Resources/HGSSEvolutionArtwork/**", "../../../App/Resources/HGSSEggArtwork/**", "../../../App/Resources/HGSSPictureEffects/**", "../../../App/Resources/HGSSPokemonPictureMetadata/**", "../../../App/Resources/HGSSNativeWindowArtwork/**", "../../../App/Resources/HGSSBattlefieldArtwork/**", "../../../App/Resources/HGSSMovePresentationFlags.json", "../../../App/Resources/HGSSLoungeArtwork/scenes/**", "../../../App/Resources/HGSSFieldWindowArtwork/**",
                        "../../../App/Resources/PokemonSprites/**", "../../../App/Resources/PokemonMenuIcons/menu-*-shiny.png", "../../../App/Resources/PokemonMenuIcons/PokemonShinyMenuIcons.json", "../../../App/Resources/MasterBallArt/**", "../../../App/Resources/StarterBriefcaseArtwork/**",
                        "../../../App/Resources/PokemonMenuIcons/menu-133.png", "../../../App/Resources/PokemonMenuIcons/menu-134.png",
                        "../../../App/Resources/PokemonMenuIcons/menu-2.png", "../../../App/Resources/PokemonMenuIcons/menu-25.png", "../../../App/Resources/PokemonMenuIcons/menu-41.png", "../../../App/Resources/PokemonMenuIcons/menu-56.png", "../../../App/Resources/PokemonMenuIcons/menu-74.png", "../../../App/Resources/PokemonMenuIcons/menu-129.png"],
            dependencies: [.target(name: "PetPresentation")]
        )
    ]
)
