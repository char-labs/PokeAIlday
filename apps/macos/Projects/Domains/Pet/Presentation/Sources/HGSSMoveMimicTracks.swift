import CoreGraphics
import Foundation

/// Native58 Mimic. Source2AEA0/2AE14, using existing Pokémon-copy slots0,1,2.
struct HGSSMoveMimicTracks {
    struct SlotPose: Equatable {
        let slot: Int
        let scale: CGSize?
        /// Relative to the target's current body centre (already minus shadow height).
        let yOffsetDS: Int?
        let animationTick: Int
        let visible: Bool?
        let drawPriority: Int
        let usesSceneBGPriority = true
        let affineOverwriteMode: Int?
    }
    static func duration(taskID: Int) -> Int? { taskID == 58 ? 11 : nil }
    static func frames(taskID: Int, at age: Int, attackerIsPlayer: Bool,
                       targetFootDistanceDS: Double?, targetShadowHeightDS: Int) -> [SlotPose]? {
        guard taskID == 58, age >= 0, let distance = targetFootDistanceDS, distance.isFinite else { return nil }
        // The constructor only registers the callback: callback k (age k) shows step k.
        let count = min(10, age), start = 256, end = 20 * 256 / 100
        let fixed = start * 4096 + HGSSMoveFixedMath.increment(delta: end - start, count: 10) * count
        let scaleY = Double(fixed >> 12) / 256
        let rawScale = Double(fixed) / 4096 / 256
        let correction = Int(floor(2 * distance * (1 - rawScale) + 0.5)) / 2
        // Raw battler types3/4 use alternate ordering only in doubles; singles are0/1.
        let priority = [60, 70, 50]
        return (0...2).map { slot in
            // 2AEA0 passes 100 -> 20 for both axes to 2590.
            SlotPose(slot: slot, scale: slot == 0 ? CGSize(width: scaleY, height: scaleY) : nil,
                     yOffsetDS: slot == 0 ? correction + targetShadowHeightDS : nil,
                     animationTick: count,
                     // Source cleanup writes slot0,slot1,slot1 (not slot2). Preserve that graph.
                     visible: age >= 11 && slot < 2 ? false : nil,
                     drawPriority: priority[slot], affineOverwriteMode: slot == 0 ? 2 : nil)
        }
    }
}
