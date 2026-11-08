/// Presentation-only phases of a party defeat, resolved and saved once before playback.
public enum LocalDefeatStage: Equatable, Sendable {
    case sceneFade, blackout, exitFade, rescue, rescueExit, recovered

    public var advancesAutomatically: Bool {
        self == .sceneFade || self == .exitFade || self == .rescueExit
    }
    public var isRecoveryScreen: Bool {
        self == .rescue || self == .rescueExit || self == .recovered
    }
}
