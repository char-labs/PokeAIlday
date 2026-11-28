import Foundation

/// Marks a nearby battle (spec 2026-11-28-local-network-battle). Both apps hold the same value.
public struct LinkBattleContext: Codable, Equatable, Sendable {
    /// The trainer-battle id of every nearby battle; no badge, prize or leader text keys off it.
    public static let gymID = "link-battle"
    static let rulesVersion = "link-battle-v1"

    public let battleID: UUID
    public let requester: UUID
    public let accepter: UUID
    public let rule: LinkBattleRule
    public let size: LinkBattleSize

    public init(battleID: UUID, requester: UUID, accepter: UUID, rule: LinkBattleRule, size: LinkBattleSize) {
        self.battleID = battleID; self.requester = requester; self.accepter = accepter; self.rule = rule; self.size = size
    }
}

public enum LinkBattleSide: String, Codable, Sendable { case requester, accepter }

/// Runs a nearby battle on a scratch `TrainerGame` that is never saved. Both apps lay it out the same way
/// (the requester is always the player side) so the same seed and actions give the same `digest`;
/// only the text depends on `viewer`.
public struct LinkBattleEngine {
    public private(set) var game = TrainerGame()
    public let viewer: LinkBattleSide

    /// `seed` is the requester's half XOR the accepter's half. `opponentName` is the viewer's opponent,
    /// shown in the opening "{name} sent out {pokemon}!" (msg_0197 974).
    public init(context: LinkBattleContext, requesterParty: [GamePokemon], accepterParty: [GamePokemon],
                seed: UInt64, viewer: LinkBattleSide, opponentName: String = "") {
        self.viewer = viewer
        game.pokemon = requesterParty
        let foeLead = viewer == .requester ? accepterParty.first : requesterParty.first
        let log = foeLead.map {
            L10n.t("{name|이/가} {pokemon|을/를} 내보냈다!", ["name": opponentName, "pokemon": PokemonDisplayName.name(of: $0)])
        } ?? ""
        game.beginLinkBattle(context, opponents: accepterParty, seed: seed, log: log)
    }

    public var digest: String { LinkBattleDigest.make(game) }
}
