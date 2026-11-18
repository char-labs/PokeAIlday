/// One end-of-turn residual page (pret/pokeheartgold subscripts 0023/0026/0059/0069/0094/0098/0137/0169).
/// Transient; never persisted.
public struct LocalBattleResidualFeedback: Equatable, Sendable {
    public enum Order: Equatable, Sendable {
        /// Poison, burn, Aqua Ring: message, WaitButtonABTime 30, animation, then the HP bar.
        case messageFirst
        /// Bind family, Ingrain, Curse, Nightmare: animation, message, wait, then the HP bar.
        case animationFirst
        /// Leech Seed: animation, both HP bars, then the message.
        case drainBeforeMessage
    }

    /// archive61 common animation (`BATTLE_ANIMATION_*`).
    public let battleAnimationID: Int
    /// Battler the effect belongs to: it is animated, and its HP changes (the seeded one for Leech Seed).
    public let isPlayer: Bool
    public let order: Order

    public init(battleAnimationID: Int, isPlayer: Bool, order: Order) {
        self.battleAnimationID = battleAnimationID
        self.isPlayer = isPlayer
        self.order = order
    }

    /// sub0069 plays from the seeder (attacker) to the seeded battler; the others animate their own battler.
    public var drains: Bool { order == .drainBeforeMessage }

    /// sub0059 picks the animation by the trapping move (Bind 33 … Sand Tomb 39).
    static func bindAnimation(moveID: Int?) -> Int {
        [35: 34, 83: 35, 463: 36, 128: 37, 250: 38, 328: 39][moveID ?? 0] ?? 33
    }
}

/// A residual effect recorded while it is applied: the log line it printed and both HPs around it.
struct LocalResidualPage {
    let log: Int
    let battleAnimationID: Int
    let order: LocalBattleResidualFeedback.Order
    let before: (pet: Int, recipient: Int)
    let after: (pet: Int, recipient: Int)
}
