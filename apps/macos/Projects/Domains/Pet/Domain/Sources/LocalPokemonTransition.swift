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

    /// "{pokemon}, 나와라!" for the viewer's own side, "{pokemon|이/가} 나왔다!" for the foe's.
    static func sendOutMessage(_ pokemon: GamePokemon, isPlayer: Bool) -> String {
        let name = PokemonDisplayName.name(of: pokemon)
        return isPlayer != LinkBattleViewpoint.mirrored
            ? L10n.t("{pokemon}, 나와라!", ["pokemon": name]) : L10n.t("{pokemon|이/가} 나왔다!", ["pokemon": name])
    }
}
