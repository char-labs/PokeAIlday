import CoreGraphics
import Foundation

/// Native71 (0222B988/0222B898): three horizontal15-update passes, instant
/// Y/Z row changes, and one completion check after each fixed12 interpolation.
enum HGSSMoveSnatchTracks {
    /// The constructor only registers 2B898; its first callback runs on the next
    /// tick, so the picture stays put on the creation tick (move 289 variant 1 capture).
    static let firstCallbackDelay = 1
    static let duration = 49 + firstCallbackDelay
    struct Frame: Equatable {
        var actorOffset: CGPoint
        var actorZ: Int
        var stage: Int
        var completed: Bool
    }

    /// 2B898's internal3475C/3494C calls push the actor's picture, replace it
    /// with the actor's own species facing the other way, then pop it again.
    /// 2B898 builds their context with 1C7B8 mode 3, which selects the attacker for
    /// both the picture slot and the species (the same choice as picture mode 3).
    /// They are picture changes, not BG2 copies or additional clone sprites.
    static func pictureEvents(startFrame: Int, args: [Int], targetIsActor: Bool) -> [HGSSMovePictureTracks.Event] {
        guard args.first == 2, !targetIsActor else { return [] }
        return [.init(frame: startFrame + 15 + firstCallbackDelay, opcode: 68, arguments: [3]),
                .init(frame: startFrame + 31 + firstCallbackDelay, opcode: 69, arguments: [])]
    }

    static func frame(args: [Int], at age: Int, actorIsPlayer: Bool,
                      targetIsActor: Bool = false, actorPoint: CGPoint? = nil,
                      originalZ: Int? = nil) -> Frame? {
        // 32020's mask2 selects the actor. This is the only mask used by native71
        // in the467 original move scripts; other masks need their own selected pose.
        guard args.first == 2, age >= firstCallbackDelay, age < duration else { return nil }
        let tick = age - firstCallbackDelay, lastTick = duration - 1 - firstCallbackDelay
        let actorReferenceX = actorIsPlayer ? 64 : 192
        let initialX = actorPoint.map { Int($0.x / 2) } ?? actorReferenceX
        let destinations = actorIsPlayer ? [335, -80, actorReferenceX] : [-80, 335, actorReferenceX]
        let restoredZ = originalZ ?? (actorIsPlayer ? -512 : -640)
        let depths = actorIsPlayer ? [10, -650, restoredZ] : [-650, 10, restoredZ]
        let phase = min(2, tick / 16)
        var x = initialX
        for stage in 0...phase {
            // 22268 uses FX_Div on the signed fixed12 delta, then222B4 accumulates it
            // before an arithmetic shift. Do not snap the last pixel to its goal.
            let increment = HGSSMoveFixedMath.increment(delta: destinations[stage] - x, count: 15)
            let updates = stage < phase ? 15 : min(15, tick - stage * 16 + 1)
            x = ((x * 4096) + increment * updates) >> 12
        }
        let y = phase == 1 && !targetIsActor ? (actorIsPlayer ? -64 : 64) * 2 : 0
        return Frame(actorOffset: .init(x: Double((x - initialX) * 2), y: Double(y)), actorZ: depths[phase],
            stage: tick == lastTick ? 3 : phase, completed: tick == lastTick)
    }
}
