import Foundation

/// How a nearby battle ended for this player (spec 2026-11-28-local-network-battle).
public enum LinkBattleOutcome: String, Codable, Sendable { case win, loss, draw }

/// The running score against one trainer, kept by that trainer's ID; the name is only the latest one seen.
public struct LinkBattleRecord: Codable, Equatable, Sendable {
    public var name: String
    public var wins: Int
    public var losses: Int
    public var draws: Int
    public var lastBattleAt: Date
}

/// A result saved here whose other side has not said it saved too.
public struct UnconfirmedLinkBattle: Codable, Equatable, Sendable {
    public let id: UUID
    public let peer: UUID
    public let outcome: LinkBattleOutcome
    /// BP this win added, taken back with the result; nil for a battle without BP.
    public var battlePoints: Int? = nil
}

extension TrainerGame {
    public static let linkBattleHistoryLimit = 16

    /// Adds one result. False, changing nothing, when this battle is already counted.
    @discardableResult
    public mutating func recordLinkBattle(id: UUID, peer: TradeTrainer, outcome: LinkBattleOutcome, at date: Date,
                                          battlePoints: Int = 0) -> Bool {
        guard !recentLinkBattleIDs.contains(id) else { return false }
        var record = linkBattleRecords[peer.id] ?? LinkBattleRecord(name: peer.name, wins: 0, losses: 0, draws: 0, lastBattleAt: date)
        record.name = peer.name
        record.lastBattleAt = date
        switch outcome {
        case .win: record.wins += 1
        case .loss: record.losses += 1
        case .draw: record.draws += 1
        }
        linkBattleRecords[peer.id] = record
        // Only a win pays, once per battle ID (the recent list refuses a repeat).
        let before = self.battlePoints
        if outcome == .win { addBattlePoints(battlePoints) }
        let paid = self.battlePoints - before
        unconfirmedLinkBattles.append(UnconfirmedLinkBattle(id: id, peer: peer.id, outcome: outcome, battlePoints: paid > 0 ? paid : nil))
        recentLinkBattleIDs = Array((recentLinkBattleIDs + [id]).suffix(Self.linkBattleHistoryLimit))
        return true
    }

    /// The other side saved it too; the result stays.
    public mutating func confirmLinkBattle(_ id: UUID) {
        unconfirmedLinkBattles.removeAll { $0.id == id }
    }

    /// The other side did not save it: take back this one result. Does nothing for a battle that is not unconfirmed.
    public mutating func retractLinkBattle(_ id: UUID) {
        guard let entry = unconfirmedLinkBattles.first(where: { $0.id == id }) else { return }
        unconfirmedLinkBattles.removeAll { $0.id == id }
        addBattlePoints(-(entry.battlePoints ?? 0))
        // The ID stays in the recent list: it keeps being refused as a duplicate and the list stays full for `hasRecordedLinkBattle`.
        guard var record = linkBattleRecords[entry.peer] else { return }
        switch entry.outcome {
        case .win: record.wins = max(0, record.wins - 1)
        case .loss: record.losses = max(0, record.losses - 1)
        case .draw: record.draws = max(0, record.draws - 1)
        }
        linkBattleRecords[entry.peer] = record
    }

    /// "Did this battle get saved on your side?" A battle older than the last sixteen is answered as saved.
    public func hasRecordedLinkBattle(_ id: UUID) -> Bool {
        recentLinkBattleIDs.contains(id) || recentLinkBattleIDs.count >= Self.linkBattleHistoryLimit
    }

    public var linkBattleTotals: (wins: Int, losses: Int, draws: Int) {
        linkBattleRecords.values.reduce((0, 0, 0)) { ($0.0 + $1.wins, $0.1 + $1.losses, $0.2 + $1.draws) }
    }
}
