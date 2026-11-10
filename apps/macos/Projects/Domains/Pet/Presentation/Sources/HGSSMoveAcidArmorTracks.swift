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
        // The constructor's own scanline writes already reach the display (move 151 capture).
        if (0...41).contains(age), first <= last {
            // C870 runs once directly in the constructor. It writes row r to
            // buffer slot r - 1, and the HBlank DMA applies slot i to line i + 1.
            let updates = min(24,age + 1)
            let x = (HGSSMoveFixedMath.increment(delta:80 * side,count:24) * updates) >> 12
            let y = (HGSSMoveFixedMath.increment(delta:40,count:24) * updates) >> 12
            for row in first...last {
                xs[row] = -left - ((first + 40 - row) * x) / 100
                ys[row] = -top - ((last - row) * y) / 100
            }
            // sub_02014CBC executes after the native owner (owner priority+1) and
            // adds its 192-entry sine table to slots first...last. sub_02014C60
            // precomputes the table with FX_Mul rounding followed by the source
            // arithmetic integer conversion.
            // Its first run is one frame after the owner's constructor.
            let phase = (((age - 1) * 80) % 19200) / 100
            for row in first...min(last,190) where age >= 1 {
                let index = (phase + row - first) % 192
                let angle = (index * 910) & 65535
                let wave = Int(floor((HGSSParticleSimulation.sine(angle) * Double(side * 32768) + 2048) / 4096 / 4096))
                xs[row + 1] += wave
            }
        }
        let a: Int, b: Int
        // BLDALPHA is a direct register write; it leads the latched scanline buffer by one frame.
        let blendAge = age + 1
        if blendAge <= 24 { a = 31; b = 0 }
        else if blendAge <= 41 {
            let n = min(16,blendAge - 24)
            a = max(0,(31 * 4096 + HGSSMoveFixedMath.increment(delta:-31,count:16) * n) >> 12)
            b = (HGSSMoveFixedMath.increment(delta:31,count:16) * n) >> 12
        } else if blendAge <= 50 { a = 0; b = 31 }
        else {
            let n = min(16,blendAge - 50)
            a = (HGSSMoveFixedMath.increment(delta:31,count:16) * n) >> 12
            b = max(0,(31 * 4096 + HGSSMoveFixedMath.increment(delta:-31,count:16) * n) >> 12)
        }
        return Frame(rows:(0..<192).map { Row(destinationYDS:$0,sourceOffsetXDS:xs[$0],sourceOffsetYDS:ys[$0]) },
            pictureOriginDS:CGPoint(x:Double(left),y:Double(top)),blendAlphaA:a,blendAlphaB:b,
            hidesActor:age < 67,completed:age >= 68)
    }
}
