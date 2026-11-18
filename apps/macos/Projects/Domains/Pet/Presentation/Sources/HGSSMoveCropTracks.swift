import CoreGraphics
import Foundation

/// Native67 Dig cropping. Source25CC4 and25B38/25BC4/25C50, pokepic.c DrawAll.
struct HGSSMoveCropTracks {
    struct Sample: Equatable {
        let selector: Int
        let sourceRectDS: CGRect?
        let bodyYOffsetDS: Int
        let active: Bool
        var hidesShadow: Bool { sourceRectDS != nil }
        var restoresAffine: Bool { !active }
    }
    static func duration(taskID: Int, args: [Int], sourceFootDistanceDS: Double?) -> Int? {
        guard taskID == 67, args.count >= 5, [2, 8].contains(args[0]),
              let distance = sourceFootDistanceDS, distance.isFinite else { return nil }
        let h = 40 + Int(distance), step = Int(Int16(truncatingIfNeeded: args[3]))
        let mode = args.count > 5 && args[5] != 0
        guard h >= 0, step != 0, !mode || step > 0 else { return nil }
        // Each callback waits interval ticks. Source finishes strictly beyond the endpoint.
        return (h / abs(step) + 1) * max(1, args[4]) + 1
    }
    static func sample(taskID: Int, args: [Int], at age: Int, sourceFootDistanceDS: Double?) -> Sample? {
        guard age >= 0, let duration = duration(taskID: taskID, args: args, sourceFootDistanceDS: sourceFootDistanceDS),
              let distance = sourceFootDistanceDS else { return nil }
        if age >= duration { return Sample(selector: args[0], sourceRectDS: nil, bodyYOffsetDS: 0, active: false) }
        let h = 40 + Int(distance), step = Int(Int16(truncatingIfNeeded: args[3]))
        // The sink and rise captures (move 91 variants 0 and 1) show every step one tick after
        // the callback count alone gives.
        let mode = args.count > 5 && args[5] != 0
        let updates = (age + (mode ? 1 : 0)) / max(1, args[4])
        let rect: CGRect, offset: Int
        if mode {
            rect = CGRect(x: 0, y: max(0, h - updates * step), width: 80, height: updates * step)
            offset = 0
        } else if step > 0 {
            rect = CGRect(x: 0, y: 0, width: 80, height: max(0, h - updates * step))
            offset = updates * step
        } else {
            rect = CGRect(x: 0, y: 0, width: 80, height: min(h, -updates * step))
            offset = h + updates * step
        }
        return Sample(selector: args[0], sourceRectDS: rect, bodyYOffsetDS: offset, active: true)
    }
}
