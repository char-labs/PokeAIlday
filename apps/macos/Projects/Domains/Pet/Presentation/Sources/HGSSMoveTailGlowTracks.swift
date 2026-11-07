import CoreGraphics

/// Native59:0222B130/0222AFAC. Clone offsets are relative to the drawn picture centre.
struct HGSSMoveTailGlowTracks {
    static let duration = 22
    struct Frame: Equatable {
        let actorOffset: CGPoint
        let cloneOffsets: [CGPoint]
        let paletteTone: Int
        let alphaA: Int
        let alphaB: Int
        let bgPriority: Int
    }
    static func frame(at age: Int) -> Frame? {
        guard age >= 0, age < duration else { return nil }
        func x(count: Int) -> Int {
            if age <= 10 {
                return (HGSSMoveFixedMath.increment(delta: 48, count: count) * min(count, max(0, age))) >> 12
            }
            let returnCount = count == 8 ? 9 : count
            return (48 * 4096 + HGSSMoveFixedMath.increment(delta: -48, count: returnCount) * min(returnCount, age - 10)) >> 12
        }
        return Frame(actorOffset: CGPoint(x: x(count: 3) * 2, y: 0),
                     cloneOffsets: [CGPoint(x: x(count: 6) * 2, y: 0), CGPoint(x: x(count: 8) * 2, y: 0)],
                     paletteTone: 196, alphaA: 8, alphaB: 8, bgPriority: 2)
    }
}
