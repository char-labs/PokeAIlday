/// Explicit transient feedback; never persisted as a permanent Pokemon status.
public struct LocalBattleConfusion: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case inflicted, active, selfHit }
    public let isPlayer: Bool
    public let phase: Phase

    public init(isPlayer: Bool, phase: Phase) {
        self.isPlayer = isPlayer
        self.phase = phase
    }
}
