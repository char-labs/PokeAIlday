import Foundation

/// A single atomic file couples account/source high-water marks and pending wire batches.
/// Callers must stop collecting on logout and only acknowledge a successful server response.
public final class ActivityOutbox: @unchecked Sendable {
    private struct Account: Codable, Equatable {
        var cursors: [String: Int64] = [:]
        var batches: [ActivityBatch] = []
    }

    private struct State: Codable, Equatable {
        var formatVersion = 1
        var activeAccountId: UUID?
        var accounts: [String: Account] = [:]
    }

    public enum Failure: Error {
        case unsupportedFormat
        case invalidSource
    }

    private let fileURL: URL
    private let lock = NSLock()
    private var state: State

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            state = try JSONDecoder().decode(State.self, from: Data(contentsOf: fileURL))
            guard state.formatVersion == 1 else { throw Failure.unsupportedFormat }
        } else {
            state = State()
        }
    }

    @discardableResult
    public func observe(accountId: UUID, sources: [ActivitySourceSnapshot], epochId: String?) throws -> Int64 {
        try lock.withLock {
            var next = state
            let switchedAccount = next.activeAccountId != accountId
            next.activeAccountId = accountId
            let key = accountId.uuidString
            var account = next.accounts[key] ?? Account()
            var ranges: [ActivityRange] = []
            var added: Int64 = 0
            // Copies can report the same source; coalesce before advancing its cursor.
            let observations = Dictionary(grouping: sources, by: \.sourceKey)
            for sourceKey in observations.keys.sorted() {
                let observations = observations[sourceKey]!
                guard sourceKey.count == 64, sourceKey.allSatisfy({ "0123456789abcdef".contains($0) }),
                      observations.allSatisfy({ $0.totalCredits >= 0 && $0.totalCredits <= Int64.max / 100 }) else {
                    throw Failure.invalidSource
                }
                let total = observations.map(\.totalCredits).max()!
                let previous = account.cursors[sourceKey]
                let eligiblePrevious = previous ?? (observations.allSatisfy(\.allowsInitialCredits) ? 0 : nil)
                account.cursors[sourceKey] = max(previous ?? 0, total)
                guard !switchedAccount, !observations.contains(where: \.requiresBaseline),
                      let previous = eligiblePrevious, total > previous else { continue }
                let (sum, overflow) = added.addingReportingOverflow(total - previous)
                guard !overflow else { throw Failure.invalidSource }
                added = sum
                for start in stride(from: previous, to: total, by: 1_000_000) {
                    ranges.append(ActivityRange(sourceKey: sourceKey, startCredit: start, endCredit: min(start + 1_000_000, total)))
                }
            }
            for start in stride(from: 0, to: ranges.count, by: 100) {
                account.batches.append(ActivityBatch(epochId: epochId, activities: Array(ranges[start..<min(start + 100, ranges.count)])))
            }
            next.accounts[key] = account
            try persist(next)
            return added
        }
    }

    public func pendingBatches(accountId: UUID) -> [ActivityBatch] {
        lock.withLock { state.accounts[accountId.uuidString]?.batches ?? [] }
    }

    public func acknowledge(accountId: UUID, batchId: UUID) throws {
        try lock.withLock {
            var next = state
            let key = accountId.uuidString
            guard var account = next.accounts[key], account.batches.contains(where: { $0.batchId == batchId }) else { return }
            account.batches.removeAll { $0.batchId == batchId }
            next.accounts[key] = account
            try persist(next)
        }
    }

    public func suspendCollection() throws {
        try lock.withLock {
            var next = state
            next.activeAccountId = nil
            try persist(next)
        }
    }

    /// Force an atomic durability probe before an updater is allowed to terminate the app.
    public func checkpoint() throws {
        try lock.withLock {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: fileURL, options: .atomic)
        }
    }

    private func persist(_ next: State) throws {
        guard next != state else { return }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: fileURL, options: .atomic)
        state = next
    }
}
