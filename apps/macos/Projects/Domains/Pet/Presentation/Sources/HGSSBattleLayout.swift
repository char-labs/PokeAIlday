import Foundation
import PetDomain

enum HGSSBattleMode {
    case wild, trainer, link

    /// HGSS msg_0197 965 "A wild X appeared!"; trainer and link opponents are introduced by name.
    func introduction(of opponent: GamePokemon) -> String {
        self == .wild ? PokemonDisplayName.wildAnnouncement(for: opponent)
                      : L10n.t("상대 {pokemon|이/가} 나타났다!", ["pokemon": PokemonDisplayName.name(of: opponent)])
    }
}

enum HGSSBattleLayout {
    static let canvas = CGSize(width: 512, height: 384)
    static let stage = CGRect(x: 0, y: 0, width: 512, height: 288)
    static let message = CGRect(x: 0, y: 288, width: 512, height: 96)
    static let opponentHUD = CGRect(x: 0, y: 40, width: 256, height: 64)
    static let playerHUD = CGRect(x: 256, y: 192, width: 256, height: 96)
    static let playerTarget = CGPoint(x: 128, y: 220)
    static let opponentTarget = CGPoint(x: 384, y: 120)
    // Fixed feet baselines keep different APNG canvas sizes from moving the platform.
    static let playerBaseline: CGFloat = 284
    static let opponentBaseline: CGFloat = 184

    static func pixel(_ value: CGFloat) -> CGFloat { floor(value / 2) * 2 }
}

enum HGSSBattleHUDMetrics {
    enum HealthTier: Equatable { case green, yellow, red }

    static func healthTier(current: Int, maximum: Int) -> HealthTier {
        guard maximum > 0 else { return .red }
        let ratio = Double(max(0, current)) / Double(maximum)
        return ratio <= 0.2 ? .red : ratio <= 0.5 ? .yellow : .green
    }

    static func healthPixels(current: Int, maximum: Int, width: Int = 48) -> Int {
        guard maximum > 0, current > 0, width > 0 else { return 0 }
        return max(1, min(width, Int(floor(Double(width) * Double(current) / Double(maximum)))))
    }

    static func experienceFraction(_ pokemon: GamePokemon) -> Double {
        let progression = pokemon.progression
        guard progression.profile.level < 100 else { return 0 }
        if progression.pendingEvolution != nil,
           progression.battleExperienceProgress?.snapshotNormalizedExperience != progression.profile.experience { return 1 }
        return min(1, max(0, Double(progression.profile.experience - progression.profile.level * 100) / 100))
    }

    static func experiencePixels(_ pokemon: GamePokemon, width: Int = 96) -> Int {
        Int(floor(Double(width) * experienceFraction(pokemon)))
    }
}
