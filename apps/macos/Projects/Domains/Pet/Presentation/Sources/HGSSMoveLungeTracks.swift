import CoreGraphics
import Foundation

/// Source native47/48 callbacks30A70/30BF8; DS offsets are doubled for the app canvas.
struct HGSSMoveLungeTracks {
    struct Pose: Equatable {
        let actor: Bool
        let offset: CGPoint
    }
    static func duration(taskID: Int) -> Int? {
        switch taskID { case 47: return 38; case 48: return 29; default: return nil }
    }
    static func frame(taskID: Int, at age: Int, attackerIsPlayer: Bool) -> Pose? {
        guard let duration = duration(taskID: taskID), age >= 0, age < duration else { return nil }
        // The Pokepic buffer presents the task's preceding pose.
        let poseAge = age - 1
        let actor = taskID == 47
        let sign = (actor ? attackerIsPlayer : !attackerIsPlayer) ? 1 : -1
        func point(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: x * 2, y: y * 2) }
        func line(_ from: Int, _ to: Int, _ step: Int) -> Int {
            // Both movement phases have four callbacks; the FX12 increments divide exactly.
            (from * 4096 + (to - from) * 1024 * step) >> 12
        }
        let shake = [4, 0, -4, 0]
        var offset = CGPoint.zero
        if actor {
            switch poseAge {
            case 1...16: offset = point(shake[(poseAge - 1) % 4], 0)
            case 18...21: offset = point(line(0, 40 * sign, poseAge - 17), line(0, -7 * sign, poseAge - 17))
            case 22...31: offset = point(40 * sign, -7 * sign)
            case 32...35: offset = point(line(40 * sign, 0, poseAge - 31), line(-7 * sign, 0, poseAge - 31))
            default: break
            }
        } else {
            switch poseAge {
            case 1...4: offset = point(line(0, -40 * sign, poseAge), line(0, 16 * sign, poseAge))
            case 5: offset = point(-40 * sign, 16 * sign)
            case 6...21:
                // 30C7C reads the previous Pokepic position before the next shake delta.
                let shakeOffset = [4, 4, 0, 0][(poseAge - 6) % 4]
                offset = point(-40 * sign + shakeOffset, 16 * sign)
            case 22: offset = point(-40 * sign, 16 * sign)
            case 23...26: offset = point(line(-40 * sign, 0, poseAge - 22), line(16 * sign, 0, poseAge - 22))
            default: break
            }
        }
        return Pose(actor: actor, offset: offset)
    }
}
