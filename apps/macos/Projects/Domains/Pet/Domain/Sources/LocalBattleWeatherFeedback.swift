/// End-of-turn weather page from the original UFC weather states. Transient; never persisted.
public struct LocalBattleWeatherFeedback: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// WeatherContinue: prepared message, then the common weather animation.
        case continues
        /// OverworldHail (0272): the common animation precedes the opening message.
        case overworldStart
        /// Residual damage: message, wait, then UpdateHp flicker on the hurt battler.
        case damage(isPlayer: Bool)
        /// Ability heal (Dry Skin in rain): NO_BLINK HP scroll first, then the message and WaitButtonABTime 30.
        case heal(isPlayer: Bool)
        /// Raining/Sandstorm/Sun/HailEnd: message only.
        case ends
    }

    public let kind: String
    public let phase: Phase

    public init(kind: String, phase: Phase) {
        self.kind = kind
        self.phase = phase
    }

    public var healsHP: Bool { if case .heal = phase { return true } else { return false } }

    /// battle_controller_player.c UFC_STATE_* tempData.
    public var battleAnimationID: Int? {
        switch kind {
        case "rain": return 19
        case "hail": return 20
        case "sandstorm": return 21
        case "sun": return 22
        default: return nil
        }
    }
}
