import Foundation

/// A game command. `name` and the server fields (`item`, `pokemonID`, `moveSlot`) keep the strings analytics, logs and
/// the preserved online path used before commands were typed.
public enum GameCommand: Equatable, Sendable {
    case startBattle
    case startGym(GymBadge)
    case startTrainerBattle(SpecialTrainer)
    /// A beaten leader again, on its rematch schedule (`GymRematch`).
    case rematchGym(GymBadge)
    /// Johto stage 5: the next Johto leader, and a beaten one on its rematch schedule (`JohtoGym`).
    case startJohtoGym(JohtoGymBadge)
    case rematchJohtoGym(JohtoGymBadge)
    /// The next of the Elite Four or Lance, or Silver once a week (`JohtoBoss`).
    case startJohtoBoss(JohtoBoss)
    case switchGym(to: UUID)
    case forfeitGym
    case runAway
    /// `nil` sends no slot; -1 is Struggle.
    case strike(slot: Int?)
    case capture(ball: InventoryItem)
    case purchase(InventoryItem, quantity: Int)
    /// `on: nil` uses the item on the active Pokémon.
    case useItem(InventoryItem, on: UUID?, moveSlot: Int?)
    case rest
    case resumeEntry
    case resumeFainted
    case refreshLearning
    // Only the dormant online path sends these; a local game ignores them.
    case encounter
    case claimEncounterNotification
    case learnMove(moveID: Int, pokemonID: UUID, slot: Int)
    case chooseActive(UUID)
    case release(UUID)
    case acceptEvolution
    case cancelEvolution
    case takeControl

    public var name: String {
        switch self {
        case .startBattle: "startBattle"
        case .startGym: "startGym"
        case .startTrainerBattle: "startTrainerBattle"
        case .rematchGym: "rematchGym"
        case .startJohtoGym: "startJohtoGym"
        case .rematchJohtoGym: "rematchJohtoGym"
        case .startJohtoBoss: "startJohtoBoss"
        case .switchGym: "switchGym"
        case .forfeitGym: "forfeitGym"
        case .runAway: "runAway"
        case .strike: "strike"
        case .capture: "capture"
        case .purchase: "purchase"
        case .useItem: "useItem"
        case .rest: "rest"
        case .resumeEntry: "resumeEntry"
        case .resumeFainted: "resumeFainted"
        case .refreshLearning: "refreshLearning"
        case .encounter: "encounter"
        case .claimEncounterNotification: "claimEncounterNotification"
        case .learnMove: "learnMove"
        case .chooseActive: "chooseActive"
        case .release: "release"
        case .acceptEvolution: "acceptEvolution"
        case .cancelEvolution: "cancelEvolution"
        case .takeControl: "takeControl"
        }
    }

    public var item: String? {
        switch self {
        case let .startGym(badge), let .rematchGym(badge): badge.rawValue
        case let .startJohtoGym(badge), let .rematchJohtoGym(badge): badge.rawValue
        case let .startJohtoBoss(boss): boss.rawValue
        case let .strike(slot): slot.map(String.init)
        case let .capture(ball): ball.rawValue
        case let .purchase(item, _): item.rawValue
        case let .useItem(item, _, _): item.rawValue
        case let .learnMove(moveID, _, _): String(moveID)
        default: nil
        }
    }

    public var pokemonID: UUID? {
        switch self {
        case let .switchGym(id), let .chooseActive(id), let .release(id): id
        case let .useItem(_, id, _): id
        case let .learnMove(_, id, _): id
        default: nil
        }
    }

    public var moveSlot: Int? {
        switch self {
        case let .useItem(_, _, slot): slot
        case let .learnMove(_, _, slot): slot
        default: nil
        }
    }
}
