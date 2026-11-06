/// Presentation-only focus. Eligibility still comes from the supplied action.
struct ItemActionNavigation {
    enum Outcome: Equatable { case dismiss, activate, consumed, help }
    private(set) var index = 1

    mutating func reset(hasAction: Bool) { index = hasAction ? 1 : 0 }

    mutating func handle(_ key: GameKey, hasAction: Bool, canAct: Bool) -> Outcome {
        switch key {
        case .help: return .help
        case .cancel, .back: return .dismiss
        case .left, .up: index = 0
        case .right, .down: index = hasAction ? 1 : 0
        case .confirm:
            if index == 0 || !hasAction { return .dismiss }
            if canAct { return .activate }
        default: break
        }
        return .consumed
    }
}
