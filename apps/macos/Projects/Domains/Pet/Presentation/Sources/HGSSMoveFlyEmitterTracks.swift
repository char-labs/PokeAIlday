import Foundation

/// Native73's262E8/260F8 current-emitter vertical line, not a body transform.
enum HGSSMoveFlyEmitterTracks {
    static func position(args: [Int], at age: Int, actor: HGSSParticleSimulation.Vector,
                         target: HGSSParticleSimulation.Vector) -> HGSSParticleSimulation.Vector? {
        guard args.count >= 5, age >= 0, args[3] > 0 else { return nil }
        let selected = args[1] == 0 ? actor : target
        let packed = UInt32(truncatingIfNeeded:args.dropFirst(5).first ?? 0)
        let presteps = Int(packed >> 16)
        let end = Int(packed & 65535)
        let count = args[3]
        let selectedY = Int(selected.y / 172)
        //31DD0 replaces the selected endpoint with(0,0x68d0,0),
        //then262E8 restores the other endpoint's X, leaving a vertical line.
        let from = args[2] == 0 ? 156 : selectedY
        let to = args[2] == 0 ? selectedY : 156
        //262E8 only applies explicit presteps;260F8 consumes the delay before advancing.
        let advance = max(0,age - max(0,args[4]))
        //A nonzero low16 range sets1c=end+1 in the constructor;260F8's
        //range gate therefore leaves the constructor placement untouched.
        let updates = min(count,presteps + ((end == 0 || end == 255) ? advance : 0))
        let fixed = from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:count) * updates
        return .init(x:Double(Int(selected.x / 172) * 172),y:Double((fixed >> 12) * 172),z:selected.z)
    }
}
