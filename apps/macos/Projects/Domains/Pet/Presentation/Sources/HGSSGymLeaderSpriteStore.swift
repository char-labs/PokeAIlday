import AppKit

@MainActor
enum HGSSGymLeaderSpriteStore {
    private static let ids: Set<String> = ["boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth"]

    static func image(gymId: String, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        guard ids.contains(gymId) else { return nil }
        return SpriteAnimation.load(name: gymId, directory: "TrainerSprites", bundle: bundle)?.image(tick: tick)
    }
}
