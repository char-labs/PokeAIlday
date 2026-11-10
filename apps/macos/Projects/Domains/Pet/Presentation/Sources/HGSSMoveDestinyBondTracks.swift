import CoreGraphics
import Foundation

/// Native32 DestinyBond262, original copied actor/target affine sequence.
/// Source2F848/2F764/2F434/2F4D4/2F600/2F6C0. Singles keep partner copies2/3 hidden.
struct HGSSMoveDestinyBondTracks {
    struct SlotPose: Equatable {
        let slot: Int
        let visible: Bool
        let scale: CGSize
        let offsetDS: CGPoint
        let pivotDS: CGPoint
        let paletteBlackAmount: Int
        let alphaA: Int
        let alphaB: Int
        let drawPriority = 100
        let bgPriority = 1
        let translucent = true
        let affineOverwriteMode = 2
    }
    static func duration(taskID: Int) -> Int? { taskID == 32 ? 51 : nil }
    static func frames(taskID: Int, at age: Int, actorFootDistanceDS: Double?, actorShadowHeightDS: Int) -> [SlotPose]? {
        guard taskID == 32, age >= 0, let distance = actorFootDistanceDS, distance.isFinite else { return nil }
        // The reference capture shows every copy pose one frame after its callback;
        // the blend register is not delayed (fade-out steps on ticks 41...48).
        let alphaAge = age
        let age = max(0, age - 1)
        func fixed(_ from: Int, _ to: Int, count: Int, step: Int) -> Int {
            from * 4096 + HGSSMoveFixedMath.increment(delta: to - from, count: count) * step
        }
        let a: Int, b: Int
        if alphaAge == 0 { a = 0; b = 16 }
        else if alphaAge < 41 {
            let step = min(8, alphaAge)
            a = fixed(0, 8, count: 8, step: step) >> 12; b = fixed(16, 8, count: 8, step: step) >> 12
        } else {
            let step = min(8, alphaAge - 40)
            a = fixed(8, 0, count: 8, step: step) >> 12; b = fixed(8, 16, count: 8, step: step) >> 12
        }
        var actorX = 256, actorY = 256 * 4096, targetX = 256, targetY = 256, targetOffset = 0
        if age >= 10 {
            actorY = fixed(256, 512, count: 8, step: min(7, age - 9))
        }
        if age >= 17 {
            actorX = fixed(256, 25, count: 4, step: min(4, age - 16)) >> 12
            actorY = 512 * 4096
        }
        if age >= 24 {
            targetX = 51; targetY = 512
            // Measured on the reference capture: the copy starts 64 px above the
            // target and descends 8 px per frame until it rests on the target.
            targetOffset = -64 + 8 * min(8, age - 23)
        }
        if age >= 32 {
            let step = min(8, age - 31)
            targetX = fixed(51, 256, count: 8, step: step) >> 12
            targetY = fixed(512, 256, count: 8, step: step) >> 12
        }
        let correction = Int(floor(2 * distance * (1 - Double(actorY) / 4096 / 256) + 0.5)) / 2
        return (0...3).map { slot in
            let actor = slot == 0
            return SlotPose(slot: slot, visible: actor ? (9..<21).contains(age) : slot == 1 && (24..<47).contains(age),
                            scale: CGSize(width: Double(actor ? actorX : targetX) / 256,
                                          height: Double(actor ? actorY >> 12 : targetY) / 256),
                            offsetDS: actor ? CGPoint(x: 0, y: age >= 10 ? correction : 0) : CGPoint(x: 0, y: targetOffset),
                            pivotDS: slot == 1 ? CGPoint(x: 0, y: 40) : .zero,
                            paletteBlackAmount: actor ? (age >= 9 ? 8 : 0) : slot == 1 && age >= 24 ? 8 : 0,
                            alphaA: a, alphaB: b)
        }
    }
}
