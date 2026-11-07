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
            switch age {
            case 1...16: offset = point(shake[(age - 1) % 4], 0)
            case 18...21: offset = point(line(0, 40 * sign, age - 17), line(0, -7 * sign, age - 17))
            case 22...31: offset = point(40 * sign, -7 * sign)
            case 32...35: offset = point(line(40 * sign, 0, age - 31), line(-7 * sign, 0, age - 31))
            default: break
            }
        } else {
            switch age {
            case 1...4: offset = point(line(0, -40 * sign, age), line(0, 16 * sign, age))
            case 5: offset = point(-40 * sign, 16 * sign)
            case 6...21: offset = point(-40 * sign + shake[(age - 6) % 4], 16 * sign)
            case 22: offset = point(-40 * sign, 16 * sign)
            case 23...26: offset = point(line(-40 * sign, 0, age - 22), line(16 * sign, 0, age - 22))
            default: break
            }
        }
        return Pose(actor: actor, offset: offset)
    }
}
