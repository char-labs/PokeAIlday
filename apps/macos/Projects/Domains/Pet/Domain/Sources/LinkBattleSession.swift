import Foundation

/// Why the asked trainer said no. `busy` means their save has a `linkBattleBlocker`.
public enum LinkBattleDecline: String, Codable, Sendable { case refused, notEnoughPokemon, busy, unavailable, retryLater }

/// One line of the nearby-battle conversation between two Macs (spec 2026-11-28-local-network-battle).
public enum BattleLinkMessage: Codable, Equatable, Sendable {
    /// Sent by the trainer who picked the other from the list; the battle is filed under `battleID` on both sides.
    case request(TradeTrainer, battleID: UUID, rule: LinkBattleRule, size: LinkBattleSize, appVersion: String, seedHalf: UInt64)
    case accept(TradeTrainer, appVersion: String, seedHalf: UInt64)
    case decline(LinkBattleDecline)
    /// This side chose its entries; they stay hidden until both are ready.
    case ready
    /// The chosen entries, in order, exactly as saved (each side prepares both parties itself).
    case party([GamePokemon])
    case action(turn: Int, step: Int, BattleLinkAction)
    /// The SHA-256 of the state after `turn`, sent once its mid-turn choices are all resolved.
    case digest(turn: Int, String)
    case forfeit
    /// This side saved the result of `battleID`.
    case recorded(UUID)
    /// "Did this battle get saved on your side?" is `recorded: nil`; the answer carries true or false.
    case battleOutcome(UUID, recorded: Bool?)
    /// Ends the session before the battle, or because the other side's party or action was refused.
    case cancel
}

/// One nearby battle as both apps run it: request, hidden entries, party exchange, lockstep turns checked by
/// digest, and the result to save. It never touches the save and never does I/O: every method returns the
/// lines to send. A line that does not fit the current step is ignored.
public struct LinkBattleSession: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// I asked and wait for the answer.
        case requesting
        /// They asked; I answer.
        case incoming
        /// Both pick entries; `isReady` tells whether this side already has.
        case choosingEntries
        /// Both are ready and this side's party is sent.
        case exchangingParties
        case battling
        /// nil: the last turn is resolved here but the other side's digest has not matched yet.
        case finished(LinkBattleOutcome?)
        case ended(Ending)
    }

    public enum Ending: Equatable, Sendable {
        case declined, cancelled, peerCancelled, disconnected, timedOut, versionMismatch, desynced, refusedParty
        /// The other app ended the running battle with `cancel`: it read an impossible line from this side, or it
        /// refused this side's party after this side had started. Void, like a desync.
        case peerVoided
    }

    public let id: UUID
    public let peer: TradeTrainer
    public let rule: LinkBattleRule
    public let size: LinkBattleSize
    public let side: LinkBattleSide
    public private(set) var phase: Phase
    public private(set) var declineReason: LinkBattleDecline?
    public private(set) var isReady = false
    /// The running battle, from both parties' arrival; `viewerGame`, `awaiting`, `turn`, `step` and `startSteps` drive the screen.
    public private(set) var engine: LinkBattleEngine?
    /// The steps of the latest resolution (a whole turn or one mid-turn choice), replaced on each one.
    public private(set) var lastSteps: [LocalBattleStep] = []
    /// Set when the other side says it saved this battle: the app confirms its own record then.
    public private(set) var peerRecorded: UUID?

    private var me: TradeTrainer?
    private let appVersion: String
    private let peerVersion: String
    private var seedHalf: UInt64
    private var peerSeedHalf: UInt64
    private var peerReady = false
    private var entries: [GamePokemon]?
    private var myDigests: [Int: String] = [:]
    private var peerDigests: [Int: String] = [:]
    private var resultHandled = false

    public init(requesting peer: TradeTrainer, as me: TradeTrainer, rule: LinkBattleRule, size: LinkBattleSize,
                appVersion: String, id: UUID = UUID(), seedHalf: UInt64 = .random(in: .min ... .max)) {
        self.id = id; self.peer = peer; self.me = me; self.rule = rule; self.size = size
        self.appVersion = appVersion; peerVersion = appVersion
        self.seedHalf = seedHalf; peerSeedHalf = 0
        side = .requester; phase = .requesting
    }

    /// nil unless `message` is a request.
    public init?(incoming message: BattleLinkMessage, appVersion: String) {
        guard case let .request(peer, battleID, rule, size, peerVersion, peerSeedHalf) = message else { return nil }
        id = battleID; self.peer = peer; self.rule = rule; self.size = size
        self.appVersion = appVersion; self.peerVersion = peerVersion
        self.peerSeedHalf = peerSeedHalf; seedHalf = 0
        side = .accepter; phase = .incoming
    }

    /// The requester's opening line.
    public var requestMessage: BattleLinkMessage? {
        guard side == .requester, let me else { return nil }
        return .request(me, battleID: id, rule: rule, size: size, appVersion: appVersion, seedHalf: seedHalf)
    }

    /// False when the asking app is another version: accepting then only tells it so, and both end.
    public var peerVersionMatches: Bool { peerVersion == appVersion }

    public mutating func accept(as me: TradeTrainer, seedHalf: UInt64 = .random(in: .min ... .max)) -> [BattleLinkMessage] {
        guard phase == .incoming else { return [] }
        self.me = me; self.seedHalf = seedHalf
        phase = peerVersionMatches ? .choosingEntries : .ended(.versionMismatch)
        return [.accept(me, appVersion: appVersion, seedHalf: seedHalf)]
    }

    public mutating func decline(_ reason: LinkBattleDecline) -> [BattleLinkMessage] {
        guard phase == .incoming else { return [] }
        phase = .ended(.declined)
        return [.decline(reason)]
    }

    /// Leaves before the battle starts; nothing is recorded. During the battle, leaving is `forfeit()`.
    public mutating func cancel() -> [BattleLinkMessage] {
        guard isBeforeBattle else { return [] }
        phase = .ended(.cancelled)
        return [.cancel]
    }

    /// No answer to the request in time (measured outside, as for trades).
    public mutating func timeOut() { if phase == .requesting { phase = .ended(.timedOut) } }

    /// A battle without a settled result is void; a settled one stands.
    public mutating func disconnected() {
        switch phase {
        case .finished(.some), .ended: break
        default: phase = .ended(.disconnected)
        }
    }

    /// Entries breaking the size rule (or the game's rules) send nothing.
    public mutating func enter(_ entries: [GamePokemon]) -> [BattleLinkMessage] {
        guard phase == .choosingEntries, !isReady, size.allowsEntry(count: entries.count),
              LinkBattleParty.prepared(entries, rule: rule) != nil else { return [] }
        self.entries = entries
        isReady = true
        return [.ready] + sendPartyIfBothReady()
    }

    public mutating func choose(_ action: BattleLinkAction) -> [BattleLinkMessage] {
        guard phase == .battling, var engine, engine.awaiting.contains(side) else { return [] }
        let turn = engine.turn, step = engine.step
        let steps = engine.apply(action, from: side)
        // nil with this side still awaited: the action was invalid and nothing changed.
        guard steps != nil || !engine.awaiting.contains(side) else { return [] }
        self.engine = engine
        return [.action(turn: turn, step: step, action)] + resolved(steps, turn: turn)
    }

    /// Only while battling: once this side's last turn is resolved and its digest sent, the result is out of its hands.
    public mutating func forfeit() -> [BattleLinkMessage] {
        guard phase == .battling else { return [] }
        phase = .finished(.loss)
        return [.forfeit]
    }

    /// The result to record, until `saved` is called.
    public var resultToSave: (id: UUID, peer: TradeTrainer, outcome: LinkBattleOutcome, battlePoints: Int)? {
        guard case let .finished(outcome?) = phase, !resultHandled else { return nil }
        return (id, peer, outcome, outcome == .win ? engine?.viewerBattlePoints ?? 0 : 0)
    }

    /// After trying to save `resultToSave`; only a saved result is announced.
    public mutating func saved(_ ok: Bool) -> [BattleLinkMessage] {
        guard resultToSave != nil else { return [] }
        resultHandled = true
        return ok ? [.recorded(id)] : []
    }

    public mutating func receive(_ message: BattleLinkMessage) -> [BattleLinkMessage] {
        switch (message, phase) {
        case let (.accept(trainer, version, half), .requesting) where trainer.id == peer.id:
            peerSeedHalf = half
            guard version == appVersion else { phase = .ended(.versionMismatch); return [.cancel] }
            phase = .choosingEntries
        case let (.decline(reason), .requesting):
            declineReason = reason
            phase = .ended(.declined)
        case (.ready, .choosingEntries) where !peerReady:
            peerReady = true
            return sendPartyIfBothReady()
        case let (.party(party), .exchangingParties):
            return start(with: party)
        case let (.action(turn, step, action), .battling):
            guard var engine, turn == engine.turn, step == engine.step, engine.awaiting.contains(side.other) else { return desync() }
            let steps = engine.apply(action, from: side.other)
            guard steps != nil || !engine.awaiting.contains(side.other) else { return desync() }
            self.engine = engine
            return resolved(steps, turn: turn)
        case let (.digest(turn, digest), .battling), let (.digest(turn, digest), .finished(nil)):
            peerDigests[turn] = digest
            compareDigests()
        case (.forfeit, .battling), (.forfeit, .finished(nil)):
            // A forfeit is sent only while its sender's battle runs, so it always wins over a result not yet matched.
            phase = .finished(.win)
        case let (.recorded(battleID), .finished(.some)) where battleID == id:
            peerRecorded = battleID
        case (.cancel, _) where isBeforeBattle:
            phase = .ended(.peerCancelled)
        case (.cancel, .battling), (.cancel, .finished(nil)):
            // Leaving a running battle forfeits it first, and a digest mismatch sends nothing (each side compares).
            // A cancel now comes from the other app's `desync()` (an impossible line from this side) or from its
            // refusing this side's party after this side had started: void either way.
            phase = .ended(.peerVoided)
        default: break
        }
        return []
    }

    /// The answer to a reconciliation query (`battleOutcome(id, recorded: nil)`), from the save's recent battle IDs.
    public static func answer(_ message: BattleLinkMessage, in game: TrainerGame) -> BattleLinkMessage? {
        guard case let .battleOutcome(id, nil) = message else { return nil }
        return .battleOutcome(id, recorded: game.hasRecordedLinkBattle(id))
    }

    private var isBeforeBattle: Bool {
        [.requesting, .incoming, .choosingEntries, .exchangingParties].contains(phase)
    }

    private mutating func sendPartyIfBothReady() -> [BattleLinkMessage] {
        guard isReady, peerReady, let entries else { return [] }
        phase = .exchangingParties
        return [.party(entries)]
    }

    private mutating func start(with party: [GamePokemon]) -> [BattleLinkMessage] {
        guard let me, let entries, size.allowsEntry(count: party.count),
              let theirs = LinkBattleParty.prepared(party, rule: rule),
              let mine = LinkBattleParty.prepared(entries, rule: rule) else {
            phase = .ended(.refusedParty)
            return [.cancel]
        }
        let mineFirst = side == .requester
        let context = LinkBattleContext(battleID: id, requester: mineFirst ? me.id : peer.id,
                                        accepter: mineFirst ? peer.id : me.id, rule: rule, size: size)
        engine = LinkBattleEngine(context: context, requesterParty: mineFirst ? mine : theirs,
                                  accepterParty: mineFirst ? theirs : mine, seed: seedHalf ^ peerSeedHalf,
                                  viewer: side, opponentName: peer.name)
        phase = .battling
        return []
    }

    /// After a resolution: the digest once the turn (with its mid-turn choices) is over, or the battle ends.
    private mutating func resolved(_ steps: [LocalBattleStep]?, turn: Int) -> [BattleLinkMessage] {
        guard let steps, let engine else { return [] }
        lastSteps = steps
        let over = engine.outcome != nil
        guard over || engine.turn != turn else { return [] }
        if over { phase = .finished(nil) }
        myDigests[turn] = engine.digest
        compareDigests()
        return [.digest(turn: turn, engine.digest)]
    }

    private mutating func compareDigests() {
        for (turn, mine) in myDigests {
            guard let theirs = peerDigests[turn] else { continue }
            guard mine == theirs else { phase = .ended(.desynced); return }
            myDigests[turn] = nil; peerDigests[turn] = nil
            if phase == .finished(nil), let engine, let outcome = engine.outcome, turn == engine.turn {
                phase = .finished(side == .requester ? outcome : outcome.flipped)
            }
        }
    }

    /// The other side sent a line that cannot happen in the same battle.
    private mutating func desync() -> [BattleLinkMessage] {
        phase = .ended(.desynced)
        return [.cancel]
    }
}

extension LinkBattleSide {
    var other: LinkBattleSide { self == .requester ? .accepter : .requester }
}

extension LinkBattleOutcome {
    var flipped: LinkBattleOutcome {
        switch self {
        case .win: .loss
        case .loss: .win
        case .draw: .draw
        }
    }
}
