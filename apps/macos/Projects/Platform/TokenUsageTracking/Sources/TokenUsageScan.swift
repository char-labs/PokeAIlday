import Foundation

/// Owns one blocking read, including the time it takes a cancelled read to finish.
@MainActor
public final class TokenUsageScan {
    private var task: Task<Void, Never>?
    public var isRunning: Bool { task != nil }

    public init() {}
    deinit { task?.cancel() }

    @discardableResult
    public func request(
        read: @escaping @Sendable () -> TokenUsageObservation,
        deliver: @escaping @MainActor @Sendable (TokenUsageObservation) -> Void
    ) -> Bool {
        guard task == nil else { return false }
        task = Task.detached { [weak self] in
            let observation = read()
            await self?.finish(observation, deliver: deliver)
        }
        return true
    }

    public func cancel() { task?.cancel() }

    private func finish(_ observation: TokenUsageObservation, deliver: (TokenUsageObservation) -> Void) {
        let cancelled = task?.isCancelled != false
        task = nil
        if !cancelled { deliver(observation) }
    }
}
