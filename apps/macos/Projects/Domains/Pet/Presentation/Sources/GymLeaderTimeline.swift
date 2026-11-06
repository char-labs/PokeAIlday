import Foundation

/// 60 Hz deterministic entrance/result. Playback and cancellation belong to the caller.
struct GymLeaderTimeline {
    let gymId: String
    let leaderName: String
    let reducedMotion: Bool
    var result: Bool? = nil

    var totalFrames: Int { reducedMotion ? 12 : result == nil ? 126 : 72 }

    func frame(at requested: Int) -> GymLeaderFrame {
        let tick = min(totalFrames, max(0, requested))
        let phase: GymLeaderFrame.Phase
        let progress: Double
        if tick == totalFrames {
            phase = .finished
            progress = 1
        } else if result != nil {
            phase = .result
            progress = Double(tick) / Double(totalFrames)
        } else if reducedMotion {
            phase = .introduction
            progress = 1
        } else if tick < 36 {
            phase = .vs
            progress = Double(tick) / 36
        } else if tick < 78 {
            phase = .introduction
            progress = Double(tick - 36) / 42
        } else {
            phase = .throwBall
            progress = Double(tick - 78) / 48
        }
        return GymLeaderFrame(gymId: gymId, leaderName: leaderName, phase: phase, tick: tick,
            progress: progress, pokemonVisible: phase == .finished || (phase == .throwBall && progress >= 0.8),
            reducedMotion: reducedMotion, playerWon: result)
    }
}
