/// Cosmetic receipt. Party state, turn cost and entry effects are already committed once.
public struct LocalPokemonTransition: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case recall, forcedExit, sendOut }
    public let kind: Kind
    public let isPlayer: Bool
    public let ball: InventoryItem

    public init(kind: Kind, isPlayer: Bool, ball: InventoryItem = .pokeBall) {
        self.kind = kind
        self.isPlayer = isPlayer
        self.ball = ball
    }
}
