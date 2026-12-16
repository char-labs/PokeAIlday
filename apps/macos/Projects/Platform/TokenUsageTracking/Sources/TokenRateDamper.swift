import Foundation

/// Local play credits the first `fullRate` tokens of each minute in full and the rest of that minute at half, shared by
/// Claude and Codex, so many parallel sessions and subagents still grow faster but not in proportion
/// (spec 2026-12-16-parallel-token-damping). Minutes come from the usage rows' own timestamps, so the credit does not
/// depend on how the rows are batched into reads.
final class TokenRateDamper: @unchecked Sendable {
    static let fullRate = 6_000
    private let lock = NSLock()
    private var minutes: [Int: Int] = [:]

    func credit(_ tokens: Int, at date: Date) -> Int {
        guard tokens > 0 else { return 0 }
        return lock.withLock {
            let minute = Int((date.timeIntervalSince1970 / 60).rounded(.down))
            let before = minutes[minute, default: 0]
            let after = before + min(tokens, Int.max - before)
            minutes[minute] = after
            // Usage is only eligible within minutes of its turn, so older minutes never grow again.
            if minutes.count > 64 { minutes = minutes.filter { $0.key > minute - 30 } }
            return Self.damped(after) - Self.damped(before)
        }
    }

    static func damped(_ raw: Int) -> Int { raw <= fullRate ? raw : fullRate + (raw - fullRate) / 2 }
}
