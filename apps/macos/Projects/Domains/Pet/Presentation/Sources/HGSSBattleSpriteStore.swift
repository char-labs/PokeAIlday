import AppKit
import PetDomain

/// Offline, original-canvas HGSS sprites. Back art is never replaced with front art.
@MainActor
public struct HGSSBattleSpriteStore {
    public static func image(name: String, back: Bool, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let number = String(format: "%03d", dex)
        if !back, let animated = SpriteAnimation.load(name: "hgss-front-animated-\(number)", directory: "BattleSprites", bundle: bundle) {
            return animated.image(tick: tick)
        }
        return SpriteAnimation.load(name: "hgss-\(back ? "back" : "front")-\(number)", directory: "BattleSprites", bundle: bundle)?.image(tick: 0)
    }

}
