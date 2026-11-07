import CoreGraphics

/// Native77, constructor02225640 and callback02225504. Coordinates are app pixels.
struct HGSSMoveBatonPassTracks {
    struct Frame: Equatable {
        let selector: Int
        let offset: CGPoint
        let completed: Bool
    }
    static func duration(args: [Int]) -> Int? {
        guard args.count >= 3, [2, 4, 8, 16].contains(args[1]), args[2] & 65535 > 0 else { return nil }
        return (args[2] & 65535) + 2
    }
    static func frame(args: [Int], at age: Int, selectedIsPlayer: Bool,
                      selectedPoint: CGPoint? = nil) -> Frame? {
        guard let duration = duration(args: args), age >= 0, age < duration else { return nil }
        let count = duration - 2
        let canonical = selectedIsPlayer ? 64 : 192
        let current = Int((selectedPoint?.x ?? CGFloat(canonical * 2)) / 2)
        let offscreen = selectedIsPlayer ? -80 : 336
        let start = args[0] == 0 ? current : offscreen
        let end = args[0] == 0 ? offscreen : canonical
        let step = min(age + 1, count)
        let x = (start * 4096 + HGSSMoveFixedMath.increment(delta: end - start, count: count) * step) >> 12
        return Frame(selector: args[1], offset: CGPoint(x: (x - current) * 2, y: 0), completed: age == duration - 1)
    }
}
