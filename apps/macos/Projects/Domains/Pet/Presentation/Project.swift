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
            ]
        ),
        .target(
            name: "PetPresentationTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.pokeailday.macos.pet-presentation-tests",
            deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"],
            resources: ["../../../App/Resources/TrainerSprites/**", "../../../App/Resources/Fonts/**", "../../../App/Resources/ItemSprites/**", "../../../App/Resources/BattleSprites/**", "../../../App/Resources/MenuUIIcons/**", "../../../App/Resources/PartyUI/**", "../../../App/Resources/PokemonMenuIcons/menu-1.png",
                        "../../../App/Resources/BattleAnimationCatalog.json",
                        "../../../App/Resources/PokemonSprites/1.png", "../../../App/Resources/PokemonSprites/1.json"],
            dependencies: [.target(name: "PetPresentation")]
        )
    ]
)
