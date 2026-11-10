import CoreGraphics

/// Native70:0222B640/0222B4E0 and palette task02222E74.
struct HGSSMoveRolePlayTracks {
    static let duration = 38
    struct Frame: Equatable {
        let clone0Visible: Bool
        let clone0Scale: CGSize
        /// App-pixel centre. Source uses animation referenceY112/48 plus TARGET's actor-facing picture offset.
        let clone0Center: CGPoint
        let clone0PaletteAmount: Int
        let clone2PaletteAmount: Int
        let alphaA: Int
        let alphaB: Int
        let clone0BGPriority: Int
    }
    static func frame(at age: Int, actorIsPlayer: Bool, actorCenter: CGPoint,
                      targetActorFacingYOffsetDS: Int, contest: Bool = false) -> Frame? {
        guard age >= 0, age < duration else { return nil }
        var sx: Float = 1, sy: Float = 1
        // The final update hides the clone without committing its new affine matrix.
        for _ in 0..<min(4, max(0, age - 14)) {
            sx += Float(bitPattern: 0x3e4ccccd)
            sy -= Float(bitPattern: 0x3e4ccccd)
        }
        let actorSign = (contest ? actorIsPlayer : !actorIsPlayer) ? -1 : 1
        let x = actorCenter.x - CGFloat(32 * actorSign * 2)
        let y = ((actorIsPlayer ? 112 : 48) + targetActorFacingYOffsetDS) * 2
        let alpha = min(15, age + 1)
        // Measured on the reference capture: both palette fades reach the display one
        // frame after their callback, and the return fade starts at callback 22.
        let fade0 = min(15, max(0, age - 1))
        let fade2 = age < 22 ? fade0 : max(0, 15 - (age - 21))
        // FB78 is a literal zero in the pinned source, so X never mirrors here.
        return Frame(clone0Visible: age < 19, clone0Scale: CGSize(width: Double(sx), height: Double(sy)),
                     clone0Center: CGPoint(x: x, y: CGFloat(y)), clone0PaletteAmount: fade0,
                     clone2PaletteAmount: fade2, alphaA: alpha, alphaB: 15 - alpha,
                     clone0BGPriority: actorIsPlayer ? 1 : 2)
    }
}
