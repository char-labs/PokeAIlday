public enum LocalBattleForcedAction: Equatable, Sendable {
    case move(slot: Int)
    case recharge
}
