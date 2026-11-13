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
        case "attack": L10n.t("공격")
        case "defense": L10n.t("방어")
        case "special-attack": L10n.t("특수공격")
        case "special-defense": L10n.t("특수방어")
        case "speed": L10n.t("스피드")
        case "accuracy": L10n.t("명중률")
        case "evasion": L10n.t("회피율")
        default: stat
        }
    }

    func message(pokemon: String) -> String {
        let magnitude = abs(amount)
        let verb = amount > 0
            ? (magnitude >= 3 ? L10n.t("매우 크게 올라갔다!") : magnitude == 2 ? L10n.t("크게 올라갔다!") : L10n.t("올라갔다!"))
            : (magnitude >= 3 ? L10n.t("매우 크게 떨어졌다!") : magnitude == 2 ? L10n.t("크게 떨어졌다!") : L10n.t("떨어졌다!"))
        return L10n.t("{pokemon}의 {stat|이/가} {verb}", ["pokemon": "\(pokemon)", "stat": Self.name(stat), "verb": "\(verb)"])
    }
}
