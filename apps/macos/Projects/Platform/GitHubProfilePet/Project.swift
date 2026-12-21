import ProjectDescription
let project = Project(name: "GitHubProfilePet", targets: [
    .target(name: "GitHubProfilePet", destinations: .macOS, product: .framework,
            bundleId: "com.pokeailday.macos.github-profile-pet", deploymentTargets: .macOS("14.0"),
            sources: ["Sources/**"], dependencies: [.project(target: "PetDomain", path: "../../Domains/Pet/Domain")]),
    .target(name: "GitHubProfilePetTests", destinations: .macOS, product: .unitTests,
            bundleId: "com.pokeailday.macos.github-profile-pet-tests", deploymentTargets: .macOS("14.0"),
            sources: ["Tests/**"], dependencies: [.target(name: "GitHubProfilePet")])
])
