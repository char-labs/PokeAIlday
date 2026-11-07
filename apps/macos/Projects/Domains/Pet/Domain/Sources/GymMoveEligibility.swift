import Foundation

/// Eligibility follows actual move support; context-specific failure consumes a turn.
public enum GymMoveEligibility {
    public static func isExecutable(_ move: GameMove) -> Bool {
        move.supported != false
    }

    public static func canUseStruggle(_ moves: [GameMove]) -> Bool {
        !moves.isEmpty && !moves.contains { $0.pp > 0 && isExecutable($0) }
    }

}
