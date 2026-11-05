import ProjectDescription

let project = Project(
    name: "DesktopPetWindow",
    targets: [
        .target(
            name: "DesktopPetWindow",
            destinations: .macOS,
            product: .staticFramework,
            bundleId: "com.pokeailday.macos.desktop-pet-window",
            deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"]
        ),
        .target(
            name: "DesktopPetWindowTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.pokeailday.macos.desktop-pet-window-tests",
            deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"],
            dependencies: [.target(name: "DesktopPetWindow")]
        )
    ]
)
