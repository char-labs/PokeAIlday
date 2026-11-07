import CoreGraphics

/// Native75's nonzero subtype,26CB0. WIN0 clips the sinking copied Pokémon.
enum HGSSMoveDarkVoidTracks {
    struct Sample: Equatable {
        let offset: CGPoint
        let visible: Bool
        let windowEnabled: Bool
        let windowDS: CGRect
        let insidePlanes = 0x2f
        let outsidePlanes = 0x3f
        let animationTick: Int
    }
    static func duration(args: [Int]) -> Int? {
        guard args.count >= 6, args[5] != 0, (0...255).contains(args[1]) else { return nil }
        if args[4] == 2 || args[4] == 3 { return 0 }
        return max(1,args[1])
    }
    static func sample(args: [Int], at age: Int, originalCenter: CGPoint, seed: UInt32 = 0) -> Sample? {
        guard let duration = duration(args:args), duration > 0, age >= 0 else { return nil }
        var random = seed, threshold = 0, stage = 0, offsetDS = 0, visible = true
        func draw() -> UInt32 {
            random = random &* 1103515245 &+ 24691
            return random >> 16
        }
        for counter in 0...min(age,duration - 1) {
            switch counter {
            case 0: threshold = 35 + Int(draw() % 5)
            case 5,6:
                if draw() & 1 != 0 && stage == 0 { stage += 1; offsetDS += 4 }
            case 7:
                if stage != 1 { stage += 1; offsetDS += 4 }
            case 10,11:
                if draw() & 1 != 0 && stage == 1 { stage += 1; offsetDS += 4 }
            case 12:
                if stage != 2 { stage += 1; offsetDS += 4 }
            case 15,16:
                if draw() & 1 != 0 && stage == 2 { stage += 1; offsetDS += 4 }
            case 17:
                if stage != 3 { stage += 1; offsetDS += 4 }
            case 22,23:
                if draw() & 1 != 0 && stage == 3 { stage += 1; offsetDS += 8 }
            case 24:
                if stage != 4 { stage += 1; offsetDS += 8 }
            default:
                if counter > threshold {
                    if stage < 20 {
                        offsetDS += 4; stage += 1
                        if Int(originalCenter.y / 2) + offsetDS > 130 { visible = false }
                    } else { visible = false }
                }
            }
        }
        let completed = age >= duration - 1
        let alternate = (args.count > 6 ? args[6] : 0) != 0
        return Sample(offset:CGPoint(x:0,y:offsetDS * 2),visible:visible && !completed,
            windowEnabled:!completed,windowDS:alternate ? CGRect(x:128,y:86,width:128,height:106) : CGRect(x:0,y:160,width:128,height:32),
            animationTick:max(0,min(age + 1,duration - 1)))
    }
}
