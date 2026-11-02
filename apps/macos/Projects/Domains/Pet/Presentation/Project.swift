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
            dependencies: [.target(name: "PetPresentation")]
        )
    ]
)
