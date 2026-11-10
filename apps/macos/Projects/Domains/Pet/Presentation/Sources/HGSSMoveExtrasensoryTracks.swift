import CoreGraphics
import Foundation

/// Native37 Extrasensory326. Original copied BG2 receives alternating two-line sine/shear rows.
/// Source303A4/302A8/30170/301C4; row-1 compensates hardware HBlank register latency.
struct HGSSMoveExtrasensoryTracks {
    struct Sample: Equatable {
        let scanlineXDS: [Int]
        let targetHidden: Bool
        let completed: Bool
        let backgroundLayer = 2
        let backgroundPriority = 1
        let wrapDS = 512
    }
    static func duration(taskID: Int) -> Int? { taskID == 37 ? 56 : nil }
    static func sample(taskID: Int, at age: Int, targetCenterDS: CGPoint, targetUsesSubstitute: Bool = false) -> Sample? {
        // The constructor tick is not displayed; the reference capture shows every
        // stage, including the first, one frame after the task-relative age.
        guard taskID == 37, age >= 1, targetCenterDS.y.isFinite else { return nil }
        let age = age - 1
        var offsets = [Int](repeating: 0, count: 192)
        // The last callback's rows are never shown: the next callback clears BG2 at once,
        // while the restored Pokepic appears one frame later.
        let active = age < 53
        if active {
            let stage = age / 18, baseline = Int(targetCenterDS.y), top = baseline - 40
            let first = max(0, top - 8), end = min(192, top + 88)
            let amplitude = stage == 0 ? 65536 : stage == 1 ? -65536 : 81920
            let shear = [5, -5, 10][stage], alternate = age % 2 == 0 ? -1 : 1
            if first < end {
                for row in first..<end {
                    let bandAmplitude = amplitude + ((row & 2) != 0 ? alternate : -alternate) * 4096
                    let angle = (32767 + 0x199 * (row - first)) & 65535
                    let sine = Int(HGSSParticleSimulation.sine(angle))
                    let wave = (sine * bandAmplitude + 2048) >> 24
                    let slope = ((row - baseline) * shear) / 10
                    offsets[row] = wave + slope
                }
            }
        }
        return Sample(scanlineXDS: offsets, targetHidden: age < 54 && !targetUsesSubstitute, completed: !active)
    }
}
