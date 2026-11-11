import CoreGraphics
import Foundation

/// Native79 Nightmare166: two-pixel horizontal texture strips and an expanding WIN0.
/// Source2BC7C/2BAF4/2BADC. Uses original corrected target body centre in DS pixels.
struct HGSSMoveNightmareTracks {
    struct Sample: Equatable {
        let sourceRectDS: CGRect?
        let targetAlpha: Int?
        let windowEnabled: Bool
        let windowLeft: Int
        let windowRight: Int
        let windowTop: Int
        let windowBottom: Int
        let completed: Bool
        let insidePlanes = 0x3f
        let outsidePlanes = 0x3b
        var hidesShadow: Bool { sourceRectDS != nil }
    }
    static func duration(taskID: Int) -> Int? { taskID == 79 ? 158 : nil }
    static func sample(taskID: Int, at age: Int, targetCenterDS: CGPoint, originalTargetAlpha: Int = 31) -> Sample? {
        guard taskID == 79, age >= 0, targetCenterDS.x.isFinite, targetCenterDS.y.isFinite else { return nil }
        let cleanup = age >= 157
        let iterations = min(39, age / 4), phase = age % 4
        let expansion = min(78, iterations * 2 + (phase >= 2 ? phase - 1 : 0))
        let bottom = Int(targetCenterDS.y) + 40, left = Int(targetCenterDS.x) - 40
        // Each cycle's first callback changes the texture; the following three retain it.
        let strip = min(38, max(0, age - 1) / 4)
        // The creation frame still shows the whole picture texture at the new alpha; the strip
        // texture reaches the display from the next frame (move 166 capture, tick 4).
        let first = age == 0
        let source = age < 156 && !first ? CGRect(x: strip % 2, y: 76 - strip * 2, width: 79, height: 2) : nil
        return Sample(sourceRectDS: source, targetAlpha: cleanup ? originalTargetAlpha : 8, windowEnabled: !cleanup,
                      windowLeft: cleanup ? 0 : left & 255, windowRight: cleanup ? 0 : (left + 80) & 255,
                      windowTop: cleanup ? 0 : (bottom - expansion) & 255,
                      windowBottom: cleanup ? 0 : (bottom + expansion) & 255, completed: cleanup)
    }
}
