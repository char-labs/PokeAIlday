import Foundation

/// Native12 (CA8C/C918/C870), including the original BG scanline scroll.
/// Inputs use the raw Pokepic centre, before its shadow-height correction.
enum HGSSMoveAcidArmorTracks {
    struct Row: Equatable {
        let destinationYDS: Int
        let sourceOffsetXDS: Int
        let sourceOffsetYDS: Int
    }
    struct Frame {
        let rows: [Row]
        let pictureOriginDS: CGPoint
        let blendAlphaA: Int
        let blendAlphaB: Int
        let hidesActor: Bool
        let completed: Bool
    }
    static let duration = 69

    static func frame(at age: Int, actorPicturePoint: CGPoint, shadowHeightDS: Int,
                      attackerIsPlayer: Bool) -> Frame? {
        guard age >= 0 else { return nil }
        let left = Int(actorPicturePoint.x / 2) - 40
        let top = Int(actorPicturePoint.y / 2) - shadowHeightDS - 40
        let first = max(0,top - 8), last = min(191,top + 88)
        var xs = Array(repeating:-left,count:192)
        var ys = Array(repeating:-top,count:192)
        let side = attackerIsPlayer ? 1 : -1
        if age <= 41, first <= last {
            //C870 runs once directly in the constructor. Its read/modify/write
            //uses the previous scanline slot, wrapping row0 to row191.
            let updates = min(24,age + 1)
            let x = (HGSSMoveFixedMath.increment(delta:80 * side,count:24) * updates) >> 12
            let y = (HGSSMoveFixedMath.increment(delta:40,count:24) * updates) >> 12
            for row in first...last {
                let destination = (row + 191) % 192
                xs[destination] = -left - ((first + 40 - row) * x) / 100
                ys[destination] = -top - ((last - row) * y) / 100
            }
            //14CBC executes after the native owner (owner priority+1).
            //14C60 precomputes a192-entry sine table, using FX_Mul rounding
            //followed by the source arithmetic integer conversion.
            let phase = ((age * 80) % 19200) / 100
            for row in first...last {
                let index = (phase + row - first) % 192
                let angle = (index * 910) & 65535
                let wave = Int(floor((HGSSParticleSimulation.sine(angle) * Double(side * 32768) + 2048) / 4096 / 4096))
                xs[row] += wave
            }
        }
        let a: Int, b: Int
        if age <= 24 { a = 31; b = 0 }
        else if age <= 41 {
            let n = min(16,age - 24)
            a = max(0,(31 * 4096 + HGSSMoveFixedMath.increment(delta:-31,count:16) * n) >> 12)
            b = (HGSSMoveFixedMath.increment(delta:31,count:16) * n) >> 12
        } else if age <= 50 { a = 0; b = 31 }
        else {
            let n = min(16,age - 50)
            a = (HGSSMoveFixedMath.increment(delta:31,count:16) * n) >> 12
            b = max(0,(31 * 4096 + HGSSMoveFixedMath.increment(delta:-31,count:16) * n) >> 12)
        }
        return Frame(rows:(0..<192).map { Row(destinationYDS:$0,sourceOffsetXDS:xs[$0],sourceOffsetYDS:ys[$0]) },
            pictureOriginDS:CGPoint(x:Double(left),y:Double(top)),blendAlphaA:a,blendAlphaB:b,
            hidesActor:age < 67,completed:age >= 68)
    }
}
