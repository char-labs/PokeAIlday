import ProjectDescription
let project = Project(name: "LocalTrade", targets: [
    .target(name: "LocalTrade", destinations: .macOS, product: .framework,
            bundleId: "com.pokeailday.macos.local-trade", deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"], dependencies: [.project(target: "PetDomain", path: "../../Domains/Pet/Domain")]),
    .target(name: "LocalTradeTests", destinations: .macOS, product: .unitTests,
            bundleId: "com.pokeailday.macos.local-trade-tests", deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"], dependencies: [.target(name: "LocalTrade")])
])
