import Foundation

/// Native11: C780/C6A8/C610. The managed copy stretches independently of its source picture.
enum HGSSMoveCloneDistortion {
    struct Pose: Equatable {
        var scale: CGSize
        var offset: CGPoint
        var alphaA: Int?
        var alphaB: Int?
    }
    static func frame(at age: Int) -> Pose {
        guard age >= 0 && age < 12 else {
            return Pose(scale: CGSize(width: 1, height: 1), offset: .zero)
        }
        func axis(_ start: Int, _ end: Int, _ count: Int, _ tick: Int) -> Double {
            let from = start * 256 / 10, to = end * 256 / 10
            let delta = HGSSMoveFixedMath.increment(delta: to - from, count: count)
            return Double((from * 4096 + delta * min(count, tick)) >> 12) / 256
        }
        let x: Double, y: Double
        if age <= 7 {
            x = axis(10, 12, 7, age + 1); y = axis(10, 15, 7, age + 1)
        } else {
            x = axis(12, 10, 4, age - 7); y = axis(15, 10, 4, age - 7)
        }
        return Pose(scale: CGSize(width: x + (age % 2 == 0 ? 0.1 : -0.1), height: y),
            offset: CGPoint(x: [4.0, 0, -4, 0][age % 4], y: 0), alphaA: 28, alphaB: 15)
    }
}
