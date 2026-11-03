import ProjectDescription

let project = Project(
    name: "PokeAIlday",
    targets: [
        .target(
            name: "PokeAIlday",
            destinations: .macOS,
            product: .app,
            bundleId: "com.pokeailday.macos",
            deploymentTargets: .macOS("14.0"),
            infoPlist: .extendingDefault(with: [
                "LSApplicationCategoryType": .string("public.app-category.utilities"),
                "PokeAIldayAPIBaseURL": .string("https://api.pokeailday.example"),
                "LSUIElement": .boolean(true),
                "CFBundleURLTypes": .array([
                    .dictionary([
                        "CFBundleURLName": .string("PokeAIlday GitHub Login"),
                        "CFBundleURLSchemes": .array([.string("pokeailday")])
                    ])
                ])
            ]),
            sources: ["Sources/**"],
            resources: ["Resources/**"],
            dependencies: [
                .project(target: "PetDomain", path: "../Domains/Pet/Domain"),
                .project(target: "PetPresentation", path: "../Domains/Pet/Presentation"),
                .project(target: "DesktopPetWindow", path: "../Platform/DesktopPetWindow"),
                .project(target: "TokenUsageTracking", path: "../Platform/TokenUsageTracking")
            ]
        )
    ]
)
