import Foundation

/// Original5/22–26/35/36/44 sound commands and1100-priority helper clocks.
enum HGSSMoveSoundTimeline {
    enum Kind: Equatable { case play, pan, stop, cry }
    struct Action: Equatable {
        let frame: Int
        let kind: Kind
        var soundID: Int?
        var pan: Int?
        var volume = 127
        var cryMode = 0
        var queuePriority = 0
    }
    struct Result {
        var actions: [Action] = []
        var diagnostics: [String] = []
    }
    static func mirroredPan(_ value: Int, context: HGSSMoveScript.Context) -> Int {
        var pan = Int(Int8(truncatingIfNeeded:value))
        let actor = context.attackerIsPlayer, target = context.targetIsActor ? actor : !actor
        if !actor && target { pan = -pan }
        else if actor && target { pan = -abs(pan) }
        else if !actor && !target { pan = abs(pan) }
        if context.contest { pan = -pan }
        return Int(Int8(truncatingIfNeeded:pan))
    }
    static func make(events: [HGSSMoveScript.SoundEvent], context: HGSSMoveScript.Context,
                     actorDex: Int? = nil, durationFrames: (Int) -> Int? = { _ in nil }) -> Result {
        var result = Result()
        for event in events {
            let a = event.arguments, frame = event.frame
            func append(_ kind:Kind, sound:Int?=nil, pan:Int?=nil, at:Int?=nil, helper:Bool=false) {
                result.actions.append(Action(frame:at ?? frame,kind:kind,soundID:sound,pan:pan,queuePriority:helper ? 1 : 0))
            }
            switch event.opcode {
            case 5:
                if let id = a.first { append(.play,sound:id & 65535) }
            case 22:
                if a.count >= 2 { append(.play,sound:a[0] & 65535,pan:mirroredPan(a[1],context:context)) }
            case 23:
                if let pan = a.first { append(.pan,pan:mirroredPan(pan,context:context)) }
            case 24,35,36:
                guard a.count >= 5 else { continue }
                let start = event.opcode == 35 ? Int(Int8(truncatingIfNeeded:a[1])) : mirroredPan(a[1],context:context)
                let end = event.opcode == 35 ? Int(Int8(truncatingIfNeeded:a[2])) : mirroredPan(a[2],context:context)
                var delta = event.opcode == 35 ? Int(Int8(truncatingIfNeeded:a[3])) : mirroredPan(a[3],context:context)
                if event.opcode == 24 { delta = start == end ? 0 : (start < end ? abs(delta) : -abs(delta)) }
                append(.play,sound:a[0] & 65535,pan:start)
                let interval = a[4] & 255
                var current = 0 // Constructors deliberately leave helper+14 zero.
                let naturalEnd = min(3600,durationFrames(a[0] & 65535) ?? 3600)
                let remaining = max(0,naturalEnd - interval)
                let limit = interval + ((remaining + interval) / (interval + 1)) * (interval + 1)
                for age in stride(from:interval,through:limit,by:interval + 1) {
                    current += delta
                    append(.pan,pan:current,at:frame + age,helper:true)
                    if delta == 0 || (start < end ? current >= end : current <= end) { break }
                }
            case 25:
                guard a.count >= 4 else { continue }
                let repeats = a[3] & 255, count = repeats == 0 ? 256 : repeats
                for index in 0..<count {
                    append(.play,sound:a[0] & 65535,pan:mirroredPan(a[1],context:context),at:frame + index * ((a[2] & 255) + 1),helper:true)
                }
            case 26:
                if a.count >= 3 { append(.play,sound:a[0] & 65535,pan:mirroredPan(a[1],context:context),at:frame + (a[2] & 255),helper:true) }
            case 44:
                if let id = a.first { append(.stop,sound:id & 65535) }
            case 65:
                guard a.count >= 3, let dex = actorDex else {
                    result.diagnostics.append("Cry command requires original actor species"); continue
                }
                result.actions.append(Action(frame:frame,kind:.cry,soundID:dex,pan:mirroredPan(a[1],context:context),volume:a[2],cryMode:a[0]))
            case 29,66:
                // Source waits are retained in Script.sounds. The visual VM's
                // established frame schedule is not silently retimed here.
                break
            default: result.diagnostics.append("Unknown original sound opcode\(event.opcode)")
            }
        }
        result.actions = result.actions.enumerated().sorted {
            if $0.element.frame != $1.element.frame { return $0.element.frame < $1.element.frame }
            if $0.element.queuePriority != $1.element.queuePriority { return $0.element.queuePriority < $1.element.queuePriority }
            return $0.offset < $1.offset
        }.map(\.element)
        return result
    }
}
