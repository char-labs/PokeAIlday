import CoreGraphics
import Foundation

/// Native20 Spite180: target BG2 picture-copy sine distortion and timed blend.
/// Source2D148/2D050/2CFCC,22CCC and02014C60/02014CBC.
struct HGSSMoveSpiteTracks {
    struct Sample: Equatable {
        let scanlineXDS: [Int]
        let alphaA: Int
        let alphaB: Int
        let rasterActive: Bool
        let completed: Bool
        let backgroundLayer = 2
        let firstTargetPlanes = 0x04
        let secondTargetPlanes = 0x19
        /// Source BlendPalettes(mainBG, mask0x100,8,black), applied to the copied picture palette.
        let paletteOperationAtConstructionOnly = true
        let paletteBank = 8
        let paletteRGB555 = 0
        let paletteAmount = 8
    }
    static func duration(taskID: Int) -> Int? { taskID == 20 ? 85 : nil }
    static func sample(taskID: Int, at age: Int, targetCenterDS: CGPoint) -> Sample? {
        guard taskID == 20, age >= 0, targetCenterDS.y.isFinite else { return nil }
        func coefficient(_ from: Int, _ to: Int, _ steps: Int) -> Int {
            (from * 4096 + HGSSMoveFixedMath.increment(delta: to - from, count: 24) * steps) >> 12
        }
        let a: Int, b: Int
        if age < 58 {
            let steps = min(24, age + 1)
            a = coefficient(0, 8, steps); b = coefficient(16, 8, steps)
        } else {
            let steps = min(24, age - 57)
            a = coefficient(8, 0, steps); b = coefficient(8, 16, steps)
        }
        // The creation frame shows the blend but not yet the scanline shift (move 180 capture, tick 17).
        let active = age < 82, shifts = age > 0
        var offsets = [Int](repeating: 0, count: 192)
        if active && shifts {
            let first = max(0, Int(targetCenterDS.y) - 40), last = min(191, Int(targetCenterDS.y) + 40)
            if first <= last {
                for row in first...last {
                    let index = (row - first + age + 190) % 192
                    let sine = Int(HGSSParticleSimulation.sine((0x38e * index) & 65535))
                    offsets[row] = (sine * (5 << 12) + 2048) >> 24
                }
            }
        }
        return Sample(scanlineXDS: offsets, alphaA: a, alphaB: b, rasterActive: active, completed: age >= 84)
    }
}
