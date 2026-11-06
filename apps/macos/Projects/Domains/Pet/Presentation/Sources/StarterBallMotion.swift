import Foundation

struct StarterBallMotion: Equatable {
    let tilt: Double
    let lift: Double

    static func frame(elapsed: TimeInterval, selected: Bool, reducedMotion: Bool) -> Self {
        guard selected, !reducedMotion, elapsed.isFinite, elapsed >= 0 else { return Self(tilt: 0, lift: 0) }
        // A soft lift and damped wobble, followed by a pause between invitations.
        let phase = elapsed.truncatingRemainder(dividingBy: 2.4) / 2.4
        guard phase < 0.65 else { return Self(tilt: 0, lift: 0) }
        let progress = phase / 0.65
        let envelope = pow(sin(progress * .pi), 2)
        return Self(tilt: sin(progress * .pi * 4) * 9 * envelope, lift: 4 * envelope)
    }
}
