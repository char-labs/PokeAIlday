import Foundation

/// The actual clamped stage delta represented by one dialogue page.
public struct LocalBattleStatChange: Equatable, Sendable {
    public let isPlayer: Bool
    public let stat: String
    public let amount: Int

    public init(isPlayer: Bool, stat: String, amount: Int) {
        self.isPlayer = isPlayer; self.stat = stat; self.amount = amount
    }

    static let stats = ["attack", "defense", "special-attack", "special-defense", "speed", "accuracy", "evasion"]

    static func name(_ stat: String) -> String {
        switch stat {
        case "attack": "공격"
        case "defense": "방어"
        case "special-attack": "특수공격"
        case "special-defense": "특수방어"
        case "speed": "스피드"
        case "accuracy": "명중률"
        case "evasion": "회피율"
        default: stat
        }
    }

    func message(pokemon: String) -> String {
        let magnitude = abs(amount)
        let verb = amount > 0
            ? (magnitude >= 3 ? "매우 크게 올라갔다!" : magnitude == 2 ? "크게 올라갔다!" : "올라갔다!")
            : (magnitude >= 3 ? "매우 크게 떨어졌다!" : magnitude == 2 ? "크게 떨어졌다!" : "떨어졌다!")
        return "\(pokemon)의 \(LearningText.nominative(Self.name(stat))) \(verb)"
    }
}
