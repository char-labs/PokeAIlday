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

/// Set on the accepter's app for the whole of the opening and of each resolution, not only around text.
/// Only text helpers may read it: the name and send-out wording read the requester's side as the foe.
/// Nothing that changes state or draws random numbers may read it, so both apps stay identical.
public enum LinkBattleViewpoint {
    @TaskLocal public static var mirrored = false
    /// The viewer's opponent while a nearby battle writes its text, for "{name} withdrew {pokemon}!" (msg_0197 990)
    /// and "{name} sent out {pokemon}!" (974).
    @TaskLocal public static var foeName: String?
}

/// One trainer's choice: a move slot or a switch at the start of a turn, or a mid-turn replacement
/// (after fainting, or the Baton Pass target).
public enum BattleLinkAction: Codable, Equatable, Sendable {
    case move(slot: Int)
    case switchTo(UUID)
    case replacement(UUID)

    var replacementID: UUID? { if case let .replacement(id) = self { id } else { nil } }
}

/// Runs a nearby battle on a scratch `TrainerGame` that is never saved. Both apps lay it out the same way
/// (the requester is always the player side) so the same seed and actions give the same `digest`;
/// only the text depends on `viewer`. Both sides follow the same rules: every move, switch and
/// replacement comes from `apply`, and a mid-turn choice pauses the battle until it arrives.
public struct LinkBattleEngine: Equatable, Sendable {
    public private(set) var game: TrainerGame
    public let viewer: LinkBattleSide
    /// Opening steps (entry abilities such as Intimidate) for the battle screen to play.
    public let startSteps: [LocalBattleStep]
    /// The turn being chosen, from 1, and the choice's number within it (0 at the start of a turn).
    public private(set) var turn = 1
    public private(set) var step = 0
    private let seed: UInt64
    private let opponentName: String
    private var chosen: [LinkBattleSide: BattleLinkAction] = [:]
    /// The accepter's party order, and the last state of a fainted Pokémon (a send-out drops it from the battle).
    private let accepterParty: [GamePokemon]
    private var fallenAccepters: [UUID: GamePokemon] = [:]

    /// `seed` is the requester's half XOR the accepter's half. `opponentName` is the viewer's opponent,
    /// shown in the opening "{name} sent out {pokemon}!" (msg_0197 974).
    public init(context: LinkBattleContext, requesterParty: [GamePokemon], accepterParty: [GamePokemon],
                seed: UInt64, viewer: LinkBattleSide, opponentName: String = "") {
        self.viewer = viewer
        self.seed = seed
        self.opponentName = opponentName
        self.accepterParty = accepterParty
        var scratch = TrainerGame()
        scratch.pokemon = requesterParty
        let foeLead = viewer == .requester ? accepterParty.first : requesterParty.first
        let log = foeLead.map {
            L10n.t("{name|이/가} {pokemon|을/를} 내보냈다!", names: ["name"], ["name": opponentName, "pokemon": PokemonDisplayName.name(of: $0)])
        } ?? ""
        var steps: [LocalBattleStep] = []
        LinkBattleViewpoint.$mirrored.withValue(viewer == .accepter) {
            scratch.beginLinkBattle(context, opponents: accepterParty, seed: seed, log: log) { steps.append($0) }
        }
        game = scratch
        startSteps = viewer == .accepter ? steps.map { $0.mirrored() } : steps
    }

    /// The battle as the viewer's screen shows it; never fed back into the engine. The accepter sees its
    /// own party (in its order) as the player side and the requester's active Pokémon and bench as the foe.
    public var viewerGame: TrainerGame {
        guard viewer == .accepter, var battle = game.battle else { return game }
        var shown = game
        let bench = battle.gym?.remainingOpponents ?? []
        shown.pokemon = accepterParty.map { original in
            ([battle.wild] + bench).first { $0.id == original.id } ?? fallenAccepters[original.id] ?? original
        }
        shown.activeID = battle.wild.id
        let requesterChooses = battle.awaitsPlayerSwitch
        battle.wild = game.active ?? battle.wild
        battle.gym?.remainingOpponents = game.pokemon.filter { $0.id != game.activeID && $0.hp > 0 }
        battle.gym?.awaitingSwitch = false
        swap(&battle.playerStages, &battle.opponentStages)
        swap(&battle.playerConditions, &battle.opponentConditions)
        let accepterChoice = battle.pendingOpponentSwitch
        battle.pendingOpponentSwitch = requesterChooses ? battle.pendingPlayerSwitch ?? "faint" : nil
        battle.pendingPlayerSwitch = accepterChoice
        shown.battle = battle
        return shown
    }

    public var digest: String { LinkBattleDigest.make(game) }

    /// BP the viewer earns if it won (`TrainerGame.linkBattlePoints`); levels do not change in a link battle.
    public var viewerBattlePoints: Int {
        guard let battle = game.battle else { return 0 }
        let requesterLevels = game.pokemon.map(\.progression.profile.level)
        let accepterLevels = accepterParty.map(\.progression.profile.level)
        let requesterLeft = game.pokemon.filter { $0.hp > 0 }.count
        let accepterLeft = ([battle.wild] + (battle.gym?.remainingOpponents ?? [])).filter { $0.hp > 0 }.count
        return viewer == .requester
            ? TrainerGame.linkBattlePoints(survivors: requesterLeft, ownLevels: requesterLevels, foeLevels: accepterLevels)
            : TrainerGame.linkBattlePoints(survivors: accepterLeft, ownLevels: accepterLevels, foeLevels: requesterLevels)
    }


    /// The requester's result; the accepter reads it the other way round. nil while the battle goes on.
    public var outcome: LinkBattleOutcome? {
        guard let battle = game.battle else { return nil }
        let requesterLeft = game.pokemon.contains { $0.hp > 0 }
        let accepterLeft = battle.wild.hp > 0 || battle.gym?.remainingOpponents.contains { $0.hp > 0 } == true
        switch (requesterLeft, accepterLeft) {
        case (true, true): return nil
        case (true, false): return .win
        case (false, true): return .loss
        case (false, false): return .draw
        }
    }

    /// Who still has to choose: both at the start of a turn, only the paused side(s) mid-turn.
    public var awaiting: Set<LinkBattleSide> { needed.subtracting(chosen.keys) }

    private var needed: Set<LinkBattleSide> {
        guard outcome == nil, let battle = game.battle else { return [] }
        let paused = midTurn(battle)
        return paused.isEmpty ? [.requester, .accepter] : paused
    }

    private func midTurn(_ battle: BattleState) -> Set<LinkBattleSide> {
        var sides: Set<LinkBattleSide> = []
        if battle.awaitsPlayerSwitch { sides.insert(.requester) }
        if battle.pendingOpponentSwitch != nil { sides.insert(.accepter) }
        return sides
    }

    /// Records one side's choice. Returns the steps once every awaited choice is in, nil before that.
    /// An invalid action (no such slot or Pokémon, a fainted one, a side not awaited) returns nil and changes nothing.
    public mutating func apply(_ action: BattleLinkAction, from side: LinkBattleSide) -> [LocalBattleStep]? {
        guard awaiting.contains(side), let battle = game.battle, isValid(action, from: side, in: battle) else { return nil }
        chosen[side] = action
        guard awaiting.isEmpty else { return nil }
        let actions = chosen
        chosen = [:]
        var steps: [LocalBattleStep] = []
        fallenAccepters[battle.wild.id] = battle.wild
        LinkBattleViewpoint.$mirrored.withValue(viewer == .accepter) {
            LinkBattleViewpoint.$foeName.withValue(opponentName.isEmpty ? nil : opponentName) {
                resolve(actions, midTurn: !midTurn(battle).isEmpty) { steps.append($0) }
            }
        }
        if viewer == .accepter { steps = steps.map { $0.mirrored() } }
        if outcome == nil, let next = game.battle, midTurn(next).isEmpty { turn += 1; step = 0 } else { step += 1 }
        return steps
    }

    private func isValid(_ action: BattleLinkAction, from side: LinkBattleSide, in battle: BattleState) -> Bool {
        let midTurn = !midTurn(battle).isEmpty
        let player = side == .requester
        let own = (player ? battle.playerConditions : battle.opponentConditions) ?? [:]
        let other = (player ? battle.opponentConditions : battle.playerConditions) ?? [:]
        guard let active = player ? game.active : battle.wild, let foe = player ? battle.wild : game.active else { return false }
        let bench = player ? game.pokemon.filter { $0.id != active.id } : battle.gym?.remainingOpponents ?? []
        switch action {
        case let .move(slot):
            guard !midTurn, active.hp > 0, active.moves.indices.contains(slot) else { return false }
            if LocalBattleMoveAvailability.forcedAction(pokemon: active, conditions: own) != nil { return true }
            let moves = LocalBattleMoveAvailability.moves(pokemon: active, opponent: foe, conditions: own, opponentConditions: other)
            let available = moves.indices.filter { moves[$0].pp > 0 && moves[$0].supported != false }
            return available.isEmpty || available.contains(slot)
        case let .switchTo(id):
            // The same checks as the player's switch (`switchGym`), for either side.
            guard !midTurn, bench.contains(where: { $0.id == id && $0.hp > 0 }) else { return false }
            return !["ingrain", "trap", "mean-look"].contains { own[$0] != nil } && !LocalAbilityLifecycle.trapped(active, by: foe)
        case let .replacement(id):
            return midTurn && bench.contains { $0.id == id && $0.hp > 0 }
        }
    }

    /// Per-choice seed for `performLocalCommand` (never its random default):
    /// one draw from `LocalBattleRandom(state: seed ^ turn ^ step << 32)`.
    private var derivedSeed: UInt64 {
        var random = LocalBattleRandom(state: seed ^ UInt64(turn) ^ (UInt64(step) << 32))
        return UInt64(random.next(Int.max))
    }

    private mutating func resolve(_ actions: [LinkBattleSide: BattleLinkAction], midTurn: Bool, onStep: (LocalBattleStep) -> Void) {
        let now = Date(timeIntervalSince1970: 0), seed = derivedSeed
        if midTurn {
            // A double knockout sends out the accepter's Pokémon first, as the engine always has.
            if let id = actions[.accepter]?.replacementID { game.chooseLinkOpponent(id, now: now, onStep: onStep) }
            if let id = actions[.requester]?.replacementID {
                game.performLocalCommand(.switchGym(to: id), now: now, seed: seed, onStep: onStep)
            }
        } else {
            game.battle?.linkOpponentChoice = actions[.accepter]
            switch actions[.requester] {
            case let .move(slot)?: game.performLocalCommand(.strike(slot: slot), now: now, seed: seed, onStep: onStep)
            case let .switchTo(id)?: game.performLocalCommand(.switchGym(to: id), now: now, seed: seed, onStep: onStep)
            case .replacement?, nil: break
            }
        }
        game.battle?.linkOpponentChoice = nil
    }
}
