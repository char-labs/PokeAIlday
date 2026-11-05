import ProjectDescription
let project = Project(name: "GameNotifications", targets: [
    .target(name: "GameNotifications", destinations: .macOS, product: .framework,
            bundleId: "com.pokeailday.macos.game-notifications", deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"], dependencies: [.project(target: "PetDomain", path: "../../Domains/Pet/Domain")]),
    .target(name: "GameNotificationsTests", destinations: .macOS, product: .unitTests,
            bundleId: "com.pokeailday.macos.game-notifications-tests", deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"], dependencies: [.target(name: "GameNotifications")])
])
