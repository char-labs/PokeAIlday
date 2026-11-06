import Foundation

/// The current trainer engine has no forced-switch implementation for these escape moves.
public enum GymMoveEligibility {
    public static func isExecutable(_ move: GameMove) -> Bool {
        guard move.supported != false else { return false }
        if let id = move.moveId { return ![18, 46, 100].contains(id) }
        return !["Whirlwind", "Roar", "Teleport", "날려버리기", "울부짖기", "순간이동"].contains(move.name)
    }

    public static func canUseStruggle(_ moves: [GameMove]) -> Bool {
        !moves.isEmpty && !moves.contains { $0.pp > 0 && isExecutable($0) }
    }

}
