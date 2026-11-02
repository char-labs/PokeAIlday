import ProjectDescription

let project = Project(
    name: "TokenUsageTracking",
    targets: [
        .target(
            name: "TokenUsageTracking",
            destinations: .macOS,
            product: .framework,
            bundleId: "com.pokeailday.macos.token-usage-tracking",
            deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"],
            dependencies: [
                .project(target: "PetDomain", path: "../../Domains/Pet/Domain")
            ]
        ),
        .target(
            name: "TokenUsageTrackingTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.pokeailday.macos.token-usage-tracking-tests",
            deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"],
            dependencies: [.target(name: "TokenUsageTracking")]
        )
    ]
)
