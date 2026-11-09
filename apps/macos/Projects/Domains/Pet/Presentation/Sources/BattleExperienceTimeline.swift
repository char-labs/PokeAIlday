import Foundation

/// Fill and briefly hold every completed level rail before resetting it.
struct BattleExperienceTimeline {
    let initial: Int
    let final: Int
    private struct Segment {
        let from: Int, to: Int
        var fill: Int { max(36, min(90, to - from)) }
        var hold: Int { to % 100 == 0 ? 12 : 0 }
        var duration: Int { fill + hold }
    }
    private var segments: [Segment] {
        var result: [Segment] = [], from = initial
        while from < final {
            let to = min(final, (from / 100 + 1) * 100)
            result.append(Segment(from: from, to: to)); from = to
        }
        return result
    }
    var duration: Int { segments.reduce(0) { $0 + $1.duration } }
    private func sample(at frame: Int) -> (value: Double, fullRail: Bool) {
        guard frame < duration else { return (Double(final), false) }
        var tick = max(0, frame)
        for segment in segments {
            if tick < segment.duration {
                let progress = min(1, Double(tick) / Double(segment.fill))
                return (Double(segment.from) + Double(segment.to - segment.from) * progress,
                        tick >= segment.fill && segment.hold > 0)
            }
            tick -= segment.duration
        }
        return (Double(final), false)
    }
    func value(at frame: Int) -> Double { sample(at: frame).value }
    func fraction(at frame: Int) -> Double {
        let sample = sample(at: frame)
        if sample.fullRail { return 1 }
        guard sample.value < 10_000 else { return 0 }
        return sample.value.truncatingRemainder(dividingBy: 100) / 100
    }
    func level(initialLevel: Int, finalLevel: Int, at frame: Int) -> Int {
        let sample = sample(at: frame)
        let crossed = Int(sample.value) / 100 - initial / 100 - (sample.fullRail ? 1 : 0)
        return min(finalLevel, initialLevel + max(0, crossed))
    }
}
