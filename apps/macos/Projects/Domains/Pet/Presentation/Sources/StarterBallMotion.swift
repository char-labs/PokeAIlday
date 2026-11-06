import Foundation

struct StarterBallMotion: Equatable {
    let tilt: Double
    let lift: Double

    static func frame(elapsed: TimeInterval, selected: Bool, reducedMotion: Bool) -> Self {
        guard selected, !reducedMotion, elapsed.isFinite, elapsed >= 0 else { return Self(tilt: 0, lift: 0) }
        // Authored 12-step pixel motion: two little nudges followed by a rest.
        let poses: [(Double, Double)] = [(0, 0), (-8, 1), (-12, 2), (6, 1), (10, 2), (-5, 1), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0)]
        let pose = poses[Int((elapsed.truncatingRemainder(dividingBy: 1.2)) / 0.1) % poses.count]
        return Self(tilt: pose.0, lift: pose.1)
    }
}
