import CoreGraphics
import Foundation

/// Native49's opcode79 asset slots. These are not Pokémon-copy manager slots.
/// Source29630/29480, affine22590/2260C and foot correction22674.
struct HGSSMoveAssetNativeTasks {
    struct SlotPose: Equatable {
        let slot: Int
        let position: CGPoint
        let sequence: Int
        let animationTick: Int
        let scale: CGSize
        let alphaA: Int
        let alphaB: Int
        let visible: Bool
        /// Source FAE8()+1 for the player-side asset; nil leaves its existing priority.
        let bgPriorityOffset: Int?
        let affineOverwriteMode = 2
        let translucent = true
    }
    static func duration(taskID: Int, args: [Int]) -> Int? { taskID == 49 ? 33 : nil }

    static func frames(task: HGSSMoveScript.TaskEvent, at frame: Int, attackerIsPlayer: Bool) -> [SlotPose] {
        guard !task.sprite else { return [] }
        return frames(taskID: task.id, args: task.arguments, at: frame - task.frame, attackerIsPlayer: attackerIsPlayer)
    }
    static func frames(taskID: Int, args: [Int], at age: Int, attackerIsPlayer: Bool) -> [SlotPose] {
        guard taskID == 49, age >= 0 else { return [] }
        let selected = attackerIsPlayer ? 0 : 1
        let base = attackerIsPlayer ? CGPoint(x: 152, y: 240) : CGPoint(x: 288, y: 128)
        // The creation callback already applies the interpolators' start values and the first
        // blend step (move 57 and 330 captures, tick 5).
        var x = 256, y = 5 * 256 / 100, yAccumulator = 5 * 256 / 100 * 4096, alphaA = 1, alphaB = 30
        func accumulator(_ from: Int, _ to: Int, steps: Int) -> Int {
            // FX_Div: signed fixed-point division with the SDK's final rounding bit.
            from * 4096 + HGSSMoveFixedMath.increment(delta: to - from, count: 12) * steps
        }
        func affine(_ from: Int, _ to: Int, steps: Int) -> Int { accumulator(from, to, steps: steps) >> 12 }
        if age >= 1 {
            let steps = min(12, age)
            x = affine(256, 60 * 256 / 100, steps: steps)
            yAccumulator = accumulator(5 * 256 / 100, 150 * 256 / 100, steps: steps)
            y = yAccumulator >> 12
            // The blend register leads the OBJ affine by one callback (move 57 capture, ticks 6–16).
            alphaA = min(12, age + 1); alphaB = 31 - alphaA
        }
        if age >= 18 {
            let steps = min(12, age - 17)
            x = affine(60 * 256 / 100, 150 * 256 / 100, steps: steps)
            yAccumulator = accumulator(150 * 256 / 100, 10 * 256 / 100, steps: steps)
            y = yAccumulator >> 12
        }
        if age >= 17 {
            // The fade-out starts one callback before the second affine pass (ticks 22–33).
            let steps = min(12, age - 16)
            alphaA = max(0, 12 - steps); alphaB = min(31, 19 + steps)
        }
        //22674 uses literal16, hence distance24; fixed-point half-pixel rounding. It reads the
        // interpolator's fx accumulator, not the truncated 8.8 scale (move 57 and 330 captures, age 21).
        let correctionDS = Int(floor(48 * (1 - Double(yAccumulator) / 4096 / 256) + 0.5)) / 2
        let position = CGPoint(x: base.x, y: base.y + Double(correctionDS * 2))
        return (0...1).map { slot in
            SlotPose(slot: slot, position: position, sequence: selected == 0 ? 0 : 1,
                     animationTick: min(age + 1, 31), scale: CGSize(width: Double(x) / 256, height: Double(y) / 256),
                     alphaA: alphaA, alphaB: alphaB, visible: slot == selected && age < 31,
                     bgPriorityOffset: selected == 0 ? 1 : nil)
        }
    }
}
