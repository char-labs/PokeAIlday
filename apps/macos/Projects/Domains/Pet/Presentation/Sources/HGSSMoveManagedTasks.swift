import Foundation

/// Original managed-sprite native tasks35/63 (overlay07 241D8/25810).
/// Pose offsets use app pixels (2×DS); blend coefficients retain their raw register values.
enum HGSSMoveManagedTasks {
    struct Pose {
        var slot: Int?
        var selector: Int?
        var sourceActor: Bool?
        var hidden: Bool?
        var scale: CGSize?
        var offset: CGPoint?
        var tintRGB555: Int?
        var tintAmount = 0.0
        var blendAlphaA: Int?
        var blendAlphaB: Int?
        var diagnostics: [String] = []
    }

    static func duration(taskID: Int, args: [Int]) -> Int? {
        switch taskID {
        case 8: return 16
        case 17: return 52
        case 23: return 85
        case 26: return args.isEmpty ? nil : 22
        case 35:
            guard args.count >= 8, args[4] != 0 else { return nil }
            let packed = UInt32(truncatingIfNeeded:args[6])
            let outward = Int(packed >> 16), backward = Int(packed & 65535)
            guard outward > 0, backward > 0 else { return nil }
            return max(1,args[5]) * (outward + backward + 4) + 2
        case 63:
            guard args.count >= 6 else { return nil }
            let delta = abs((args[4] & 255) - (args[3] & 255))
            let step = abs(Int(Int8(truncatingIfNeeded:args[2])))
            guard step > 0 || delta == 0 else { return nil }
            let updates = delta == 0 ? 0 : (delta + step - 1) / step
            //22F10's first palette callback is immediate; equal-priority insertion
            //is FIFO, so25810 observes its final callback's completion that frame.
            return updates * max(1,Int(Int8(truncatingIfNeeded:args[1]))) + 1
        default: return nil
        }
    }

    static func frames(taskID: Int, args: [Int], at tick: Int,
                       sourceFootDistanceDS: Double? = nil, attackerIsPlayer: Bool = true, reversed: Bool = false) -> [Pose] {
        guard tick >= 0 else { return [] }
        if taskID == 26, let selector = args.first {
            //28D64: slot0 is copied from target for arg0=0, actor otherwise.
            //Source coordinates are picture centre minus its shadow-height;
            //the existing managed slot already carries that baseline.
            let sourceActor = selector != 0
            let player = sourceActor ? attackerIsPlayer : !attackerIsPlayer
            let side = player ? 1 : -1
            let step = min(20,tick) // Measured on the move 171 capture: the first move shows a frame later.
            let xFixed = HGSSMoveFixedMath.increment(delta:-20 * side,count:20) * step
            let yFixed = HGSSMoveFixedMath.increment(delta:20 * side,count:20) * step
            // After the creation frame the blend register leads the displayed position by one
            // callback (move 171 ticks 68–81).
            let alphaStep = tick == 0 ? 0 : min(15,tick + 1)
            let alpha = (HGSSMoveFixedMath.increment(delta:31,count:15) * alphaStep) >> 12
            let other = (31 * 4096 + HGSSMoveFixedMath.increment(delta:-31,count:15) * alphaStep) >> 12
            return [Pose(slot:0,sourceActor:sourceActor,
                offset:CGPoint(x:Double(xFixed >> 12) * 2,y:Double(yFixed >> 12) * 2),
                blendAlphaA:max(0,other),blendAlphaB:alpha)]
        }
        // The reference capture first shows these copies one frame after the
        // constructor, and every later update keeps that one-frame display lag.
        // Task 23's blend register is already written on the creation frame: the copy shows at the
        // picture's place with 15/0 (move 185 tick 17).
        if taskID == 23 && tick == 0 { return [Pose(slot:0,blendAlphaA:15,blendAlphaB:0)] }
        if taskID == 17 && tick == 0 { return [Pose(slot:0,hidden:true)] }
        let tick = taskID == 17 || taskID == 23 ? tick - 1 : tick
        if taskID == 23 {
            //DB14: two loops of the16-update ellipse; the independent
            //priority0 alpha helper runs before the native owner.
            let step = min(32,tick + 1)
            let angle = ((65535 / 16) * step) & 65535
            let side = attackerIsPlayer ? 1.0 : -1.0
            // The side-signed amplitude is multiplied before the fixed-point floor.
            let x = floor((HGSSParticleSimulation.sine(angle) * 131072 * side + 2048) / 4096 / 4096)
            let y = floor((HGSSParticleSimulation.cosine(angle) * -32768 + 2048) / 4096 / 4096)
            // The blend register is not behind the one-frame display lag of the copy: the capture
            // steps it on ticks 17, 19, … and 68, 70, … for a task created at 17 (move 185).
            let alphaTick = tick + 1
            let alpha: Int
            if alphaTick < 32 { alpha = max(0,(16 * 4096 + HGSSMoveFixedMath.increment(delta:-16,count:32) * (alphaTick + 1)) >> 12) }
            else if alphaTick < 50 { alpha = 0 }
            else { alpha = min(16,((alphaTick - 49) * 2048) >> 12) }
            // The copy is gone on the last callback frame (player-side tick 101).
            // The second coefficient is its own fixed-point ramp, so the pair sums to 15 on every
            // other frame (move 185 ticks 19…47 and 67…97).
            let other: Int
            if alphaTick < 32 { other = min(16,(HGSSMoveFixedMath.increment(delta:16,count:32) * (alphaTick + 1)) >> 12) }
            else if alphaTick < 50 { other = 16 }
            else { other = max(0,(16 * 4096 - (alphaTick - 49) * 2048) >> 12) }
            return [Pose(slot:0,hidden:tick >= 83,offset:CGPoint(x:x * 2,y:(8 + y) * 2),
                blendAlphaA:alpha,blendAlphaB:other)]
        }
        if taskID == 17 {
            //CE10 starts with literal Float(1.4), then CBFC waits for the
            //alpha helper and 33 hold callbacks before advancing22508.
            let alpha = min(16, (tick + 2) * 2)
            let steps = min(8,max(0,tick - 41))
            let scale: Double
            if steps == 0 { scale = Double(Float(bitPattern:0x3fb33333)) }
            else {
                let fixed = 358 * 4096 + HGSSMoveFixedMath.increment(delta:256 - 358,count:8) * steps
                scale = Double(fixed >> 12) / 256
            }
            return [Pose(slot:0,hidden:tick >= 50,
                scale:CGSize(width:reversed ? -scale : scale,height:scale),
                blendAlphaA:alpha,blendAlphaB:31 - alpha)]
        }
        if taskID == 8 {
            return (0..<2).map { slot in
                let local = tick - (slot == 0 ? 3 : 5)
                guard (0..<10).contains(local) else { return Pose(slot:slot,sourceActor:true,hidden:true) }
                let angle = ((65535 / 10) * (local + 1)) & 65535
                let side = attackerIsPlayer ? 1.0 : -1.0
                let x = floor(HGSSParticleSimulation.sine(angle) * 32 * side / 4096)
                let y = 8 + floor(HGSSParticleSimulation.cosine(angle) * -8 / 4096)
                return Pose(slot:slot,sourceActor:true,hidden:false,offset:CGPoint(x:x * 2,y:y * 2),
                    blendAlphaA:16,blendAlphaB:5)
            }
        }
        return frame(taskID:taskID,args:args,at:tick,sourceFootDistanceDS:sourceFootDistanceDS).map { [$0] } ?? []
    }

    static func frame(taskID: Int, args: [Int], at tick: Int,
                      sourceFootDistanceDS: Double? = nil) -> Pose? {
        guard tick >= 0, taskID == 35 || taskID == 63,
              let duration = duration(taskID:taskID,args:args) else { return nil }
        if taskID == 63 {
            let start = args[3] & 255, end = args[4] & 255
            let interval = max(1,Int(Int8(truncatingIfNeeded:args[1])))
            let step = abs(Int(Int8(truncatingIfNeeded:args[2])))
            // A zero interval argument reaches its first step one callback later (move 92 capture).
            let firstStepDelay = Int(Int8(truncatingIfNeeded:args[1])) == 0 ? 1 : 0
            let amount = min(abs(end - start),(max(0,tick - firstStepDelay) / interval) * step)
            let value = start + (end >= start ? amount : -amount)
            return Pose(selector:args[0],tintRGB555:args[5] & 32767,tintAmount:Double(value) / 16)
        }
        let packed = UInt32(truncatingIfNeeded:args[6])
        let outward = Int(packed >> 16), backward = Int(packed & 65535)
        let from = Int(Int16(truncatingIfNeeded:(args[2] * 256) / args[4]))
        let to = Int(Int16(truncatingIfNeeded:(args[3] * 256) / args[4]))
        var state = 0, repeats = max(1,args[5]), fixed = from * 4096, increment = 0, remaining = 0
        var pose = Pose(slot:args[7],sourceActor:args[0] == 0,
            blendAlphaA:args[1],blendAlphaB:16 - args[1])
        // The managed sprite shows each affine update one frame after its callback.
        for _ in 0...min(max(0,tick - 1),duration - 2) {
            switch state {
            case 0:
                fixed = from * 4096; increment = HGSSMoveFixedMath.increment(delta:to - from,count:outward); remaining = outward
                pose.scale = CGSize(width:Double(from) / 256,height:Double(from) / 256); state = 1
            case 1, 3:
                if remaining > 0 {
                    fixed += increment; remaining -= 1
                    let value = Double(fixed >> 12) / 256
                    pose.scale = CGSize(width:value,height:value)
                    let distance = sourceFootDistanceDS ?? 40
                    let rawScale = Double(fixed) / 4096 / 256
                    let correction = Int(floor(2 * distance * (1 - rawScale) + 0.5)) / 2
                    pose.offset = CGPoint(x:0,y:Double(correction) * 2)
                } else if state == 1 { state = 2 }
                else {
                    repeats -= 1
                    state = repeats > 0 ? 0 : 4
                }
            case 2:
                fixed = to * 4096; increment = HGSSMoveFixedMath.increment(delta:from - to,count:backward); remaining = backward
                state = 3
            default: break
            }
        }
        if sourceFootDistanceDS == nil, pose.offset != nil {
            pose.diagnostics.append("Managed affine FAA0 unavailable; using source default foot offset")
        }
        return pose
    }
}
