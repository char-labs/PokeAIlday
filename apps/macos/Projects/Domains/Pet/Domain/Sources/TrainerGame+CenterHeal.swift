import Foundation

/// Lounge Pokémon Center healing (docs/specs/2026-11-30-lounge-v1.md). The player sees only the gauge;
/// how it fills stays in the spec and tests.
public enum CenterHealOutcome: Equatable, Sendable {
    case healed, notReady, alreadyHealthy, notSaved
}

extension TrainerGame {
    static let centerHealSecondsGoal: TimeInterval = 28_800
    static let centerHealTokenGoal = 1_500_000

    /// 0…1. No heal on record is full; afterwards time since that heal or tokens since then, whichever is further.
    public func centerHealProgress(now: Date) -> Double {
        guard let last = lastFreeRestAt else { return 1 }
        let time = now.timeIntervalSince(last) / Self.centerHealSecondsGoal
        let tokens = Double(centerHealTokens ?? 0) / Double(Self.centerHealTokenGoal)
        return min(1, max(0, max(time, tokens)))
    }

    public func canHealAtCenter(now: Date) -> Bool { centerHealProgress(now: now) >= 1 }

    var partyNeedsHealing: Bool {
        pokemon.contains { member in
            member.hp < member.maxHP || member.status != nil || member.moves.contains { $0.pp < $0.maxPP }
        }
    }

    /// Restores faint, HP, PP and status for the whole party and starts a new cycle, or changes nothing.
    @discardableResult
    public mutating func healAtCenter(now: Date) -> CenterHealOutcome {
        guard battle == nil, canHealAtCenter(now: now) else { return .notReady }
        guard partyNeedsHealing else { return .alreadyHealthy }
        for index in pokemon.indices {
            pokemon[index].hp = pokemon[index].maxHP; pokemon[index].status = nil
            for slot in pokemon[index].moves.indices { pokemon[index].moves[slot].pp = pokemon[index].moves[slot].maxPP }
        }
        lastFreeRestAt = now
        centerHealTokens = 0
        return .healed
    }

    /// Tokens counted toward the next heal; `processedTokens` is the high-water mark, so a rescan adds nothing twice.
    mutating func countCenterHealTokens(upTo total: Int) {
        guard lastFreeRestAt != nil, total > processedTokens, processedTokens >= 0 else { return }
        centerHealTokens = min(Self.centerHealTokenGoal, (centerHealTokens ?? 0) + min(Self.centerHealTokenGoal, total - processedTokens))
    }
}
