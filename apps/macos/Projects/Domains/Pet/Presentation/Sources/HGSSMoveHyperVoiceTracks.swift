import Foundation

/// Native55 HyperVoice293 copies the normal battlefield to BG2 and distorts it through an actor OBJ-window.
/// Source2A838/2A710 and EB98/EBA4. No invented picture-copy or replacement artwork.
struct HGSSMoveHyperVoiceTracks {
    struct Sample: Equatable {
        let scanlineXDS: [Int]
        let alphaA: Int
        let alphaB: Int
        let actorHidden: Bool
        let windowEnabled: Bool
        let rasterActive: Bool
        let completed: Bool
        let objectWindowSlot = 0
        let translucentCloneSlot = 1
        let backgroundLayer = 2
        let backgroundPriority = 3
        let copiesNormalBattlefield = true
        let outsidePlanes = 0x1b
        let insideObjectPlanes = 0x17
        /// Source only writes BLDALPHA here; existing BLDCNT destination selections survive.
        let preservesBlendTargetMasks = true
        let animationTick: Int
    }
    static func duration(taskID: Int) -> Int? { taskID == 55 ? 155 : nil }
    static func sample(taskID: Int, at age: Int) -> Sample? {
        guard taskID == 55, age >= 0 else { return nil }
        func alpha(_ from: Int, _ to: Int, steps: Int) -> Int {
            (from * 4096 + HGSSMoveFixedMath.increment(delta: to - from, count: 16) * steps) >> 12
        }
        let a: Int, b: Int
        if age == 0 {
            // The creation frame still shows the picture itself: neither the window nor the
            // blend register has reached the display yet (move 293 tick 0).
            a = 16; b = 0
        } else if age < 137 {
            let steps = min(16, age + 1)
            a = alpha(16, 2, steps: steps); b = alpha(2, 16, steps: steps)
        } else {
            let steps = min(16, age - 136)
            a = alpha(2, 16, steps: steps); b = alpha(16, 2, steps: steps)
        }
        let raster = (18..<136).contains(age)
        var rows = [Int](repeating: 0, count: 192)
        if raster {
            for line in 0...160 {
                let index = (line + 191 + (age - 18) * 2) % 192
                let sine = Int(HGSSParticleSimulation.sine((364 * index) & 65535))
                rows[line] = (sine * (12 << 12) + 2048) >> 24
            }
        }
        return Sample(scanlineXDS: rows, alphaA: a, alphaB: b, actorHidden: age < 154,
                      windowEnabled: (1..<154).contains(age), rasterActive: raster, completed: age >= 154,
                      animationTick: min(154, age + 1))
    }
}
