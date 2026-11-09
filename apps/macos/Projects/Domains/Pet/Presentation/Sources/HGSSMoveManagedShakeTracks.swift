import CoreGraphics

/// Native36: high512 selects packed managed entries in323FC, not battler slot IDs.
enum HGSSMoveManagedShakeTracks {
    struct Sample {
        let offset: CGPoint
        let animationTicks: Int
    }
    static func slots(args: [Int]) -> [Int] {
        guard args.count >= 5, args[4] & 256 == 0, args[4] & 512 != 0 else { return [] }
        return Array(0..<[2,4,8,16].filter { args[4] & $0 != 0 }.count)
    }
    static func sample(args: [Int], at tick: Int) -> Sample? {
        guard args.count >= 5, tick > 0 else { return nil }
        let age = tick - 1 // The first callback initializes the motion.
        let interval = max(1,Int(Int16(truncatingIfNeeded:args[2])))
        let actions = max(0,Int(Int16(truncatingIfNeeded:args[3]))) * 4
        let last = actions > 0 ? 1 + (actions - 1) * interval : 0
        guard age <= last + 1 else { return nil }
        let sign = age >= 1 && age <= last ? [1,0,-1,0][((age - 1) / interval) % 4] : 0
        return Sample(offset:CGPoint(x:Int(Int16(truncatingIfNeeded:args[0])) * sign * 2,
            y:Int(Int16(truncatingIfNeeded:args[1])) * sign * 2),animationTicks:min(age,last))
    }
}
