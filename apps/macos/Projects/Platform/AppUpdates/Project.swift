import ProjectDescription

let project = Project(
    name: "AppUpdates",
    packages: [.remote(url: "https://github.com/sparkle-project/Sparkle", requirement: .exact("2.10.1"))],
    targets: [
        .target(name: "AppUpdates", destinations: .macOS, product: .framework,
                bundleId: "com.pokeailday.macos.app-updates", deploymentTargets: .macOS("14.0"),
                sources: ["Sources/**"], dependencies: [
                    .package(product: "Sparkle"), .project(target: "PetDomain", path: "../../Domains/Pet/Domain")
                ]),
        .target(name: "AppUpdatesTests", destinations: .macOS, product: .unitTests,
                bundleId: "com.pokeailday.macos.app-updates-tests", deploymentTargets: .macOS("14.0"),
                sources: ["Tests/**"], dependencies: [.target(name: "AppUpdates")])
    ]
)
