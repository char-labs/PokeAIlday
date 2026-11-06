import ProjectDescription

let project = Project(
    name: "PetDomain",
    targets: [
        .target(
            name: "PetDomain",
            destinations: .macOS,
            product: .framework,
            bundleId: "com.pokeailday.macos.pet-domain",
            deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"],
            resources: ["Resources/**"]
        ),
        .target(
            name: "PetDomainTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.pokeailday.macos.pet-domain-tests",
            deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"],
            dependencies: [.target(name: "PetDomain")]
        )
    ]
)
