import Foundation
import PetDomain

/// Scroll each crossed level to its end before starting the next rail.
struct BattleExperienceTimeline {
    let initial: Int
    let final: Int
    var duration: Int { max(24, min(240, (max(0, final - initial) + 1) / 2)) }
    func value(at frame: Int) -> Double {
        let progress = min(1, max(0, Double(frame) / Double(duration)))
        return Double(initial) + Double(max(0, final - initial)) * progress
    }
    func fraction(at frame: Int) -> Double {
        let value = value(at: frame)
        guard value < 10_000 else { return 0 }
        return value.truncatingRemainder(dividingBy: 100) / 100
    }
}
