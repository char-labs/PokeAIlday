import CoreGraphics
import Foundation

/// Native44 Surf57: original BG2 wave tilemap, signed scrolling/deceleration and independent alpha.
/// Source23550/233D8; args are the original eight task parameters, not normalized animation values.
struct HGSSMoveSurfTracks {
    struct Sample: Equatable {
        let artworkVariant: Int
        let scrollDS: CGPoint
        let alphaA: Int
        let alphaB: Int
        let backgroundVisible: Bool
        let completed: Bool
        let backgroundLayer = 2
        let firstTargetPlanes = 0x04
        let secondTargetPlanes = 0x39
        var imageName: String { "native-surf-\(artworkVariant)" }
    }
    static func duration(taskID: Int, args: [Int], attackerIsPlayer: Bool, contest: Bool = false) -> Int? {
        samples(taskID: taskID, args: args, attackerIsPlayer: attackerIsPlayer, contest: contest)?.count
    }
    static func sample(taskID: Int, args: [Int], at age: Int, attackerIsPlayer: Bool, contest: Bool = false) -> Sample? {
        guard age >= 0, let frames = samples(taskID: taskID, args: args, attackerIsPlayer: attackerIsPlayer, contest: contest) else { return nil }
        return frames[min(age, frames.count - 1)]
    }
    private static func samples(taskID: Int, args: [Int], attackerIsPlayer: Bool, contest: Bool) -> [Sample]? {
        guard taskID == 44, args.count >= 8, args[0] == 48 else { return nil }
        func signed(_ value: Int) -> Int { Int(Int16(truncatingIfNeeded: value)) }
        let mirror = args[5] != 0 && !attackerIsPlayer && !contest
        var x = signed(args[1]), y = signed(args[2]), vx = signed(args[3]), vy = signed(args[4])
        if mirror { x = signed(-x); y = signed(-y); vx = signed(-vx); vy = signed(-vy) }
        y = signed(y + (mirror ? -84 : 84))
        let goalA = args[6] & 65535, friction = args[7] & 65535
        var a = 0, b = 31, state = 0, counter = 0, passed = false
        var result: [Sample] = []
        for _ in 0..<4096 {
            if state >= 4 {
                result.append(Sample(artworkVariant: contest ? 2 : attackerIsPlayer ? 0 : 1, scrollDS: CGPoint(x: x, y: y),
                                     alphaA: a, alphaB: b, backgroundVisible: false, completed: true))
                return result
            }
            if state == 0 { state = 1 } // Native switch deliberately falls through on setup.
            switch state {
            case 1:
                var finished = 0
                if a < goalA - 2 { a = (a + 2) & 65535 } else { finished += 1 }
                if b > 9 { b -= 2 } else { finished += 1 }
                if finished == 2 { a = goalA; b = 7; state = 2 }
            case 2: if passed { state = 3 }
            case 3:
                var finished = 0
                if a > 2 { a -= 2 } else { finished += 1 }
                if b < 29 { b += 2 } else { finished += 1 }
                if finished == 2 { a = 0; b = 31; state = 4 }
            default: break
            }
            if vy > 0 && y >= 512 || vy < 0 && y <= -412 { passed = true }
            x = signed(x + vx); y = signed(y + vy)
            if friction < counter {
                vy = vy < 0 ? vy + 1 : 0
                vx = vx < 0 ? vx + 1 : 0
                counter = 0
            } else { counter = (counter + 1) & 65535 }
            result.append(Sample(artworkVariant: contest ? 2 : attackerIsPlayer ? 0 : 1, scrollDS: CGPoint(x: x, y: y),
                                 alphaA: a, alphaB: b, backgroundVisible: true, completed: false))
        }
        return nil // The native control packet never reaches its completion condition.
    }
}
