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

    /// "{pokemon}, 나와라!" for the viewer's own side, "{pokemon|이/가} 나왔다!" for the foe's; in a nearby battle the
    /// other trainer's send-out names them (msg_0197 974), after a switch and after a faint alike.
    static func sendOutMessage(_ pokemon: GamePokemon, isPlayer: Bool) -> String {
        let name = PokemonDisplayName.name(of: pokemon)
        if isPlayer != LinkBattleViewpoint.mirrored { return L10n.t("{pokemon}, 나와라!", ["pokemon": name]) }
        if let foe = LinkBattleViewpoint.foeName {
            return L10n.t("{name|이/가} {pokemon|을/를} 내보냈다!", names: ["name"], ["name": foe, "pokemon": name])
        }
        return L10n.t("{pokemon|이/가} 나왔다!", ["pokemon": name])
    }

    /// U-turn's return (msg_0197_01067 "{0} went back to {1}!"). The app has no player name to show, so it names
    /// the trainer generically on both sides.
    static func pivotMessage(_ pokemon: GamePokemon, isPlayer: Bool) -> String {
        L10n.t("{pokemon|은/는} 트레이너에게 돌아갔다!", ["pokemon": PokemonDisplayName.name(of: pokemon)])
    }

    /// "잘했어! {pokemon}, 돌아와!"; in a nearby battle the other trainer's recall names them (msg_0197 990).
    static func recallMessage(_ pokemon: GamePokemon, isPlayer: Bool) -> String {
        let name = PokemonDisplayName.name(of: pokemon)
        if isPlayer == LinkBattleViewpoint.mirrored, let foe = LinkBattleViewpoint.foeName {
            return L10n.t("{name|은/는} {pokemon|을/를} 불러들였다!", names: ["name"], ["name": foe, "pokemon": name])
        }
        return L10n.t("잘했어! {pokemon}, 돌아와!", ["pokemon": name])
    }
}
