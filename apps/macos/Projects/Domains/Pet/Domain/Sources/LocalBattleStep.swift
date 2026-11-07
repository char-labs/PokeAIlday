import Foundation

/// One readable dialogue page and the state reached by that action, before the next actor acts.
public struct LocalBattleStep: Equatable, Sendable {
    public let id = UUID()
    public let initialPlayerHP: Int?
    public let initialOpponentHP: Int?
    public let player: GamePokemon
    public let opponent: GamePokemon
    public let message: String
    public let move: GameMove?
    public let playerActs: Bool
    public let gymID: String?

    public init(player: GamePokemon, opponent: GamePokemon, message: String, gymID: String? = nil, initialPlayerHP: Int? = nil, initialOpponentHP: Int? = nil, move: GameMove? = nil, playerActs: Bool = true) {
        self.move = move; self.playerActs = playerActs
        self.initialPlayerHP = initialPlayerHP; self.initialOpponentHP = initialOpponentHP
        self.player = player; self.opponent = opponent; self.message = message; self.gymID = gymID
    }
}
