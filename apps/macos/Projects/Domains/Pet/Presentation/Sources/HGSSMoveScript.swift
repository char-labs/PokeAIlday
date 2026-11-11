import Foundation

/// Command boundaries and relative word offsets from HGSS overlay_07 animation scripts.
/// Particle selection and script control flow are separate from asynchronous visual task implementations.
struct HGSSMoveScript: Decodable {
    struct Command: Decodable {
        let offset: Int
        let opcode: Int
        let arguments: [Int]
        let callback: [[Int]]
        let nextOffset: Int
    }
    struct Context {
        var attackerIsPlayer = true
        var animationFlags = 0
        var battleType = 0
        var reversed = false
        var doubleBattle = false
        var variables: [Int: Int] = [:]
        var targetIsActor = false
        var actorFootDistanceDS: Double?
        var targetFootDistanceDS: Double?
        var contest = false
        var attackerPosition: Int { attackerIsPlayer ? 0 : 1 }
        var targetPosition: Int { targetIsActor ? attackerPosition : (attackerIsPlayer ? 1 : 0) }
    }
    struct EmitterEvent {
        let resourceIndex: Int
        let emitterIndex: Int
        let slot: Int
        var frame: Int
        let positionMode: Int
        let projectionType: Int
        let mirrorY: Bool
        let callback: [[Int]]
        var stopFrame: Int?
        var managerGeneration = 0
        var managerOrder = 0
    }
    struct TaskEvent {
        var frame: Int
        let id: Int
        let arguments: [Int]
        let duration: Int
        var sprite = false
        var emitterEventIndex: Int? = nil
        var spriteResources: [Int] = []
        var spriteManager: Int = 0
        var spriteSlot: Int? = nil
        var stopFrame: Int? = nil

        /// Source65/66/72: interpolate in DS pixel coordinates, then restore SPL units (172 per pixel).
        func emitterPosition(at globalFrame: Int, actor: HGSSParticleSimulation.Vector,
                             target: HGSSParticleSimulation.Vector, attackerIsPlayer: Bool = true) -> HGSSParticleSimulation.Vector? {
            let arguments = self.arguments + Array(repeating: 0, count: max(0, 10 - self.arguments.count))
            let age = globalFrame - frame
            guard age >= 0 else { return nil }
            func trig(_ angle: Int, cosine: Bool = false) -> Double {
                let index = ((angle & 65535) >> 4) & 4095
                let radians = Double(index) * 2 * .pi / 4096
                return ((cosine ? cos(radians) : sin(radians)) * 4096).rounded() / 4096
            }
            func pixel(_ value: Double) -> Int { Int(value / 172) }
            func linear(_ start: Int, _ end: Int, count: Int, step: Int) -> Int {
                let increment = HGSSMoveFixedMath.increment(delta: end - start, count: max(1, count))
                return Int(floor(Double(start * 4096 + increment * min(count, max(0, step))) / 4096))
            }
            if id == 73 { return HGSSMoveFlyEmitterTracks.position(args: self.arguments, at: age, actor: actor, target: target) }
            if id == 72, arguments.count >= 10 {
                let count = max(1, arguments[7]), step = min(count, age + 1)
                let x0 = arguments[1] * 65535 / 360, x1 = arguments[2] * 65535 / 360
                let y0 = arguments[3] * 65535 / 360, y1 = arguments[4] * 65535 / 360
                let xAngle = x0 + ((x1 - x0) / count) * step
                let yAngle = y0 + ((y1 - y0) / count) * step
                let center = arguments[8] == 0 ? actor : target
                return .init(x: center.x + floor(trig(xAngle) * Double(arguments[5])) * 172,
                             y: center.y + floor(trig(yAngle, cosine: true) * Double(arguments[6])) * 172,
                             z: center.z)
            }
            guard (id == 65 || id == 66), arguments.count >= 9 else { return nil }
            let count = max(1, arguments[4]), packed = UInt32(truncatingIfNeeded: arguments[7])
            let lastWrite = packed & 65535
            let previousSteps = Int(packed >> 16)
            // Task 65 publishes the initial step in its constructor. A bounded
            // range starts the callback's write counter past its final write.
            let holdsInitialPosition = id == 65 && lastWrite != 0 && lastWrite != 255
            let elapsedSteps = holdsInitialPosition ? 0 : max(0, age - (id == 65 ? max(0, arguments[3]) : 0))
            let step = min(count, previousSteps + elapsedSteps)
            let start = arguments[6] == 1 ? target : actor
            let end = arguments[6] == 1 ? actor : target
            let sign = attackerIsPlayer ? 1 : -1
            let x = linear(pixel(start.x), pixel(end.x) + arguments[1] * sign, count: count, step: step)
            var y = linear(pixel(start.y), pixel(end.y) + arguments[2] * sign, count: count, step: step)
            if id == 66, step > 0 {
                let angle = 0x3fff + ((0xbfff - 0x3fff) / count) * step
                //22384 re-adds the final arc offset every call once the linear walk stops rewriting y.
                let repeats = 1 + max(0, previousSteps + elapsedSteps - count)
                y += Int(floor(-Double(arguments[5]) * trig(angle, cosine: true))) * repeats
            }
            let wave: Double
            if id == 65, arguments[8] != 0 {
                // 260F8 adds GF_SinDeg directly in SPL units after the linear DS position.
                let degrees = ((360 / count) * elapsedSteps) % 360
                wave = HGSSParticleSimulation.sine(degrees * 65536 / 360)
            } else {
                wave = 0
            }
            return .init(x: Double(x * 172), y: Double(y * 172) + wave, z: start.z)
        }
    }
    struct BackgroundEvent {
        let frame: Int
        let opcode: Int
        let arguments: [Int]
        var stopFrame: Int?
        var variables: [Int: Int] = [:]
        var id: Int { arguments.first ?? 0 }
    }
    struct SoundEvent: Equatable {
        let frame: Int
        let opcode: Int
        let arguments: [Int]
    }
    struct Playback {
        var emitters: [EmitterEvent] = []
        var sounds: [SoundEvent] = []
        var soundTimingResolved = false
        var tasks: [TaskEvent] = []
        var backgrounds: [BackgroundEvent] = []
        var clones: [HGSSMoveCloneTracks.Event] = []
        var pictures: [HGSSMovePictureTracks.Event] = []
        var duration = 0
        var diagnostics: [String] = []
        var completed = false
        var commandFrames: [Int: [Int]] = [:]
    }
    let words: [Int]
    let commands: [Command]
    let diagnostics: [String]
    let targetRange: Int?
    var targetsActor: Bool { targetRange == 16 || targetRange == 32 }

    func playback(programs: [String: HGSSOriginalMoveEffects.Program], context: Context = .init(),
                  spriteDuration: ((TaskEvent) -> Int?)? = nil,
                  backgroundTiming: ((BackgroundEvent, Int) -> Int?)? = nil,
                  soundDuration: ((Int) -> Int?)? = nil, soundPlayer: ((Int) -> Int?)? = nil,
                  cryDuration: ((Int) -> Int?)? = nil,
                  particleCompletion: ((Playback) -> [Int: Int])? = nil) -> Playback {
        var context = context
        if targetsActor { context.targetIsActor = true }
        let instructions = Dictionary(uniqueKeysWithValues: commands.map { ($0.offset, $0) })
        var result = Playback(diagnostics: diagnostics)
        var offset = 0, frame = 0, steps = 0
        var generations: [Int: Int] = [:]
        var managerOrders: [Int: Int] = [:]
        result.soundTimingResolved = soundDuration != nil || cryDuration != nil
        var soundActions: [HGSSMoveSoundTimeline.Action] = []
        var soundTaskEnd = 0, cryEnd = 0
        var handles: [Int: Int] = [:]
        var slots: [Int: Int] = [:], projection: [Int: Int] = [:], mirrors: [Int: Bool] = [:]
        var variables = context.variables
        var loops: [(start: Int, remaining: Int)] = []
        var returns: [Int] = []
        func note(_ message: String) {
            if !result.diagnostics.contains(message) { result.diagnostics.append(message) }
        }
        func endFrame(_ event: EmitterEvent) -> Int {
            guard let program = programs[String(event.resourceIndex)], program.emitters.indices.contains(event.emitterIndex) else { return event.frame }
            let emitter = program.emitters[event.emitterIndex]
            let end = event.frame + emitter.delay + emitter.life + emitter.particleLife + (emitter.child?[3] ?? 0) + 2
            return min(event.stopFrame ?? end, end)
        }
        func completion(waitForTaskRetirement: Bool = false, emitterObservationLag: Int = 1) -> (emitters: Int, tasks: Int) {
            // Only already-issued commands participate: future spawns cannot delay this wait.
            let ends = particleCompletion?(result) ?? [:]
            // VM1100 precedes same-priority native tasks and the SPL update in this queue pass.
            let emitterEnd = result.emitters.enumerated().map { index, event in
                ends[index].map { $0 + (event.stopFrame == nil ? emitterObservationLag : 0) } ?? endFrame(event)
            }.max() ?? frame
            let taskEnd = result.tasks.map { task -> Int in
                guard let linked = task.emitterEventIndex, let end = ends[linked],
                      let travel = Self.taskDuration(id: task.id, arguments: task.arguments) else {
                    let end = task.frame + task.duration
                    // Frenzy Plant's root sprite task is also observed one pass late.
                    if waitForTaskRetirement, task.sprite, [1, 7, 12, 19, 24].contains(task.id), task.duration > 0 { return end + 1 }
                    guard waitForTaskRetirement, !task.sprite, task.duration > 0 else { return end }
                    // The VM observes these tasks' final callbacks on the next pass.
                    // The native palette constructor skips partner selectors in singles.
                    let hasPaletteTarget = context.doubleBattle || ![4, 16].contains(task.arguments.first ?? 0)
                    let observesRetirement = [4, 5, 6, 10, 11, 13, 14, 15, 19, 20, 30, 31, 36, 50, 51, 53, 55, 60, 68].contains(task.id) || (task.id == 34 && hasPaletteTarget)
                    return end + (observesRetirement ? 1 : 0)
                }
                return max(task.frame + travel, end + 1)
            }.max() ?? frame
            return (emitterEnd, taskEnd)
        }
        func recordSound(_ event: SoundEvent) {
            guard let soundDuration else { return }
            let timeline = HGSSMoveSoundTimeline.make(events:[event],context:context,durationFrames:soundDuration)
            for action in timeline.actions {
                guard let id = action.soundID else { continue }
                if action.kind == .play {
                    guard let length = soundDuration(id), length >= 0 else { note("Original sound duration missing for\(id)"); continue }
                }
                if action.kind == .play || action.kind == .stop { soundActions.append(action) }
            }
            if [24,25,26,35,36].contains(event.opcode) {
                let helpers = timeline.actions.filter { $0.queuePriority == 1 }
                soundTaskEnd = max(soundTaskEnd,(helpers.map(\.frame).max() ?? event.frame) + 1)
            }
        }
        func latestSoundEnd() -> Int {
            guard let soundDuration else { return 0 }
            var voices: [(id: Int, player: Int?, end: Int)] = []
            let ordered = soundActions.enumerated().sorted {
                ($0.element.frame, $0.element.queuePriority, $0.offset) < ($1.element.frame, $1.element.queuePriority, $1.offset)
            }
            for (_, action) in ordered {
                guard let id = action.soundID else { continue }
                if action.kind == .stop {
                    voices.removeAll { $0.id == id }
                } else if let length = soundDuration(id) {
                    let player = soundPlayer?(id)
                    // The original battle SE players each have one sequence slot.
                    voices.removeAll { $0.end <= action.frame || (player != nil && $0.player == player) }
                    voices.append((id, player, length == Int.max ? Int.max : action.frame + length))
                }
            }
            return voices.map(\.end).max() ?? 0
        }
        while steps < 20000, frame <= 3600 {
            guard let command = instructions[offset] else { note("Invalid script target at word \(offset)"); break }
            result.commandFrames[offset, default: []].append(frame)
            steps += 1
            let args = command.arguments
            offset = command.nextOffset
            switch command.opcode {
            case 0:
                // BE20 consumes the requested delay, switches back, then BE44 executes next frame.
                frame += max(0, args[0] & 255) + 2
            case 1: frame = max(frame, completion(waitForTaskRetirement: true).tasks)
            case 2: loops.append((offset, args[0] & 255))
            case 3:
                guard let loop = loops.popLast() else { note("Loop end without start"); continue }
                if loop.remaining > 1 { loops.append((loop.start, loop.remaining - 1)); offset = loop.start }
            case 4:
                result.completed = true
                // The end command sees a retired emitter in the same pass, unlike opcode 50 (move 292 capture).
                let end = completion(emitterObservationLag: 0)
                let visualEnd = max(frame, end.emitters, end.tasks)
                if soundDuration != nil {
                    let tasksFinished = max(visualEnd,soundTaskEnd)
                    result.duration = max(tasksFinished,min(tasksFinished + 91,latestSoundEnd()))
                } else { result.duration = visualEnd }
                return result
            case 10:
                returns.append(offset)
                offset = command.offset + 1 + args[0]
            case 11:
                if let returned = returns.popLast() { offset = returned }
                else { note("Return without call") }
            case 12: variables[args[0]] = args[1]
            case 13:
                let arm = context.animationFlags & 1 != 0 ? 1 : 0
                offset = command.offset + 1 + arm + args[arm]
            case 14:
                if context.animationFlags == args[0] { offset = command.offset + 2 + args[1] }
            case 15: offset = command.offset + 1 + args[0]
            case 16, 17, 18, 21:
                result.backgrounds.append(BackgroundEvent(frame: frame, opcode: command.opcode, arguments: args, variables: variables))
                if command.opcode != 17 { note("Background transition phase not frame-validated") }
            case 19, 20:
                if let event = result.backgrounds.last(where: { [16, 18, 86].contains($0.opcode) }),
                   let timing = backgroundTiming?(event, command.opcode == 19 ? 2 : 0) {
                    frame = max(frame, event.frame + timing)
                } else { note("Unimplemented background transition wait \(command.opcode)") }
            case 85:
                // D374 starts the brightness task and immediately returns to the script.
                result.backgrounds.append(BackgroundEvent(frame: frame, opcode: 85, arguments: args, variables: variables))
            case 34:
                let targetIsPlayer = context.targetIsActor ? context.attackerIsPlayer : !context.attackerIsPlayer
                let group = context.contest ? args[2] : args[targetIsPlayer ? 1 : 0]
                result.backgrounds.append(BackgroundEvent(frame: frame, opcode: 16, arguments: [group, 0], variables: variables))
                note("Background transition phase not frame-validated")
            case 30:
                if variables[args[0], default: 0] == args[1] { offset = args[2] }
            case 33:
                if context.reversed { offset = args[0] }
            case 45:
                let id = args[0], values = Array(args.dropFirst(2))
                //D0E8 overwrites all ten shared registers before invoking the native constructor.
                variables = Dictionary(uniqueKeysWithValues: values.prefix(10).enumerated().map { ($0.offset, $0.element) })
                if id == 71 { result.pictures += HGSSMoveSnatchTracks.pictureEvents(startFrame: frame, args: values, targetIsActor: context.targetIsActor) }
                let linked = [65, 66, 72, 73].contains(id) ? handles[values.first ?? 0] : nil
                if ([7, 8, 11, 17, 22, 23, 26, 32, 35, 38, 55, 56, 58, 59, 63, 69, 70, 75].contains(id) || (80...83).contains(id)
                    || (id == 36 && !HGSSMoveManagedShakeTracks.slots(args: values).isEmpty)) {
                    result.clones.append(.init(frame: frame, opcode: id, args: values, nativeTask: true))
                }
                var duration = id == 45 ? HGSSMoveMuddyWaterTracks.duration(taskID:id,args:values,attackerIsPlayer:context.attackerIsPlayer,contest:context.contest) : id == 44 ? HGSSMoveSurfTracks.duration(taskID:id,args:values,attackerIsPlayer:context.attackerIsPlayer,contest:context.contest) : id == 67
                    ? HGSSMoveCropTracks.duration(taskID: id, args: values, sourceFootDistanceDS: values.first == 2 ? context.actorFootDistanceDS : context.targetFootDistanceDS)
                    : Self.taskDuration(id: id, arguments: values)
                if let linked, let known = duration { duration = max(known, endFrame(result.emitters[linked]) - frame) }
                result.tasks.append(TaskEvent(frame: frame, id: id, arguments: values, duration: duration ?? 0,
                    emitterEventIndex: linked))
                if duration == nil { note("Unimplemented visual task \(id)") }
            case 46, 47, 48, 49:
                let slot = args[0]
                guard let resource = slots[slot], let program = programs[String(resource)] else {
                    note("Missing SPA resource in slot \(slot)"); continue
                }
                var emitterIndex = args[1], mode = args.last!
                if command.opcode == 47 {
                    // CC54 reads slot, handle register, resource emitter, callback mode.
                    emitterIndex = args[2]
                    mode = args[3]
                } else if command.opcode == 48 {
                    let table = Self.sixDirectionTable[context.attackerPosition][context.targetPosition]
                    if table == 255 { note("Invalid six-direction emitter context"); continue }
                    emitterIndex = args[table]
                } else if command.opcode == 49 {
                    let table = Self.fourDirectionTable[context.attackerPosition][context.targetPosition]
                    if table == 255 { note("Four-direction emitter requires double battle positions"); continue }
                    emitterIndex = args[table + 1]
                }
                guard program.emitters.indices.contains(emitterIndex) else {
                    note("Emitter \(emitterIndex) outside SPA \(resource)"); continue
                }
                result.emitters.append(EmitterEvent(resourceIndex: resource, emitterIndex: emitterIndex,
                    slot: slot, frame: frame, positionMode: mode,
                    projectionType: projection[slot, default: 1], mirrorY: mirrors[slot, default: false],
                    callback: command.callback, managerGeneration: generations[slot, default: 0],
                    managerOrder: managerOrders[slot, default: 0]))
                handles[command.opcode == 47 ? args[1] : 0] = result.emitters.count - 1
            case 50: frame = max(frame, completion().emitters)
            case 51:
                slots[args[0]] = args[1]
                generations[args[0], default: 0] += 1
                // sub_02014DB4 takes the first free of 16 global entries; 02015460 updates them in that order.
                managerOrders.removeValue(forKey: args[0])
                managerOrders[args[0]] = (0..<16).first { !managerOrders.values.contains($0) } ?? 0
                frame += 4 // Source CF54 sets BE20 delay=2.
            case 53:
                for index in result.emitters.indices where result.emitters[index].slot == args[0] && result.emitters[index].stopFrame == nil {
                    result.emitters[index].stopFrame = frame
                }
                slots.removeValue(forKey: args[0])
                managerOrders.removeValue(forKey: args[0])
            case 62: projection[args[0]] = args[1] & 255
            case 63: mirrors[args[0]] = args[1] != 0
            case 64:
                let selectedPlayer = args[0] == 0 || context.targetIsActor ? context.attackerIsPlayer : !context.attackerIsPlayer
                let arm = selectedPlayer ? 0 : 1
                offset = command.offset + 2 + arm + args[1 + arm]
            case 67: variables.removeAll()
            case 70:
                let masks = [1, 2, 4, 8]
                let arm = context.battleType == 0 ? 0 : 1 + (masks.firstIndex(where: { context.battleType & $0 != 0 }) ?? 0)
                offset = command.offset + 1 + arm + args[arm]
            case 71:
                if context.reversed { offset = command.offset + 1 + args[0] }
            case 72:
                if context.targetIsActor { offset = command.offset + 1 + args[0] }
                else if context.doubleBattle { note("Same-side branch requires concrete double-battle battler positions") }
            case 78:
                let id = args[1], values = Array(args.dropFirst(9))
                let prototype = TaskEvent(frame: frame, id: id, arguments: values, duration: 0, sprite: true,
                    spriteResources: Array(args[2..<8]), spriteManager: args[0])
                let duration = spriteDuration?(prototype)
                result.tasks.append(TaskEvent(frame: frame, id: id, arguments: values, duration: duration ?? 0, sprite: true,
                    spriteResources: prototype.spriteResources, spriteManager: prototype.spriteManager))
                if duration == nil { note("Unimplemented 2D sprite task \(id)") }
                if id == 8 { note("Sprite task8 palette/main queue ordering not frame-validated") }
            case 79:
                result.tasks.append(TaskEvent(frame: frame, id: -1, arguments: [], duration: 0, sprite: true,
                    spriteResources: Array(args[2..<8]), spriteManager: args[0], spriteSlot: args[1]))
            case 80:
                for index in result.tasks.indices where result.tasks[index].sprite && result.tasks[index].spriteManager == args[0] && result.tasks[index].stopFrame == nil {
                    result.tasks[index].stopFrame = frame
                }
            case 81, 82, 83:
                // These address original Pokémon clones at0x13c, not managed79 sprites at0xdc.
                result.clones.append(.init(frame: frame, opcode: command.opcode, args: args))
                //83 stops the doubles-only DrawSprites pump; it does not hide/delete a clone.
            case 87:
                if context.battleType & 2 != 0 { offset = command.offset + 1 + args[0] }
            case 5, 22...26, 29, 35, 36, 44, 65, 66:
                let event = SoundEvent(frame:frame,opcode:command.opcode,arguments:args)
                result.sounds.append(event)
                recordSound(event)
                if command.opcode == 65, let mode = args.first, let cryDuration {
                    if let duration = cryDuration(mode) { cryEnd = frame + duration }
                    else { note("Original cry duration missing for mode\(mode)") }
                }
                if command.opcode == 29, soundDuration != nil {
                    let end = max(soundTaskEnd,latestSoundEnd())
                    if end == Int.max { note("Source sound wait requires a stop for looping sequence"); frame = 3601 }
                    else { frame = max(frame,end) }
                }
                if command.opcode == 66, cryDuration != nil { frame = max(frame,cryEnd) }
            case 8:
                // Subscreen blend registers; not a sound command.
                break
            case 73...77:
                // Original NCGR/NCLR/NCER/NANR resource tables back native sprite playback.
                break
            case 31, 32, 68, 69:
                result.pictures.append(.init(frame: frame, opcode: command.opcode, arguments: args))
            case 86:
                result.backgrounds.append(BackgroundEvent(frame: frame, opcode: 86, arguments: args, variables: variables))
            case 52:
                note("Unimplemented visual opcode \(command.opcode)")
            case 56...61:
                if command.opcode == 61 { result.pictures.append(.init(frame: frame, opcode: 61, arguments: args)) }
                result.clones.append(.init(frame: frame, opcode: command.opcode, args: args))
            default:
                note("Unimplemented opcode \(command.opcode)")
            }
        }
        if steps >= 20000 { note("Script instruction limit exceeded") }
        if frame > 3600 { note("Script frame limit exceeded") }
        let end = completion()
        result.duration = max(frame, end.emitters, end.tasks)
        return result
    }

    static func taskDuration(id: Int, arguments: [Int]) -> Int? {
        switch id {
        case 7, 22: return HGSSMoveGhostTracks.duration(taskID: id)
        case 13: return 33 // Four 100↔115% six-frame pulses, per 366CC and27FA4.
        case 14: return 31 // Three eight-frame affine changes, per36713 and280A8.
        case 16: return 44 // Flash: actor fade0→16, six-frame hold, reverse, lifecycle.
        case 19, 40, 42: return HGSSMoveAffineTasks.duration(id: id, args: arguments)
        case 17, 23, 26, 35, 38, 63, 75: return HGSSMoveCloneTracks.duration(taskID: id, args: arguments)
        case 76: return HGSSMoveRasterTracks.duration(taskID: id, args: arguments)
        case 74: return 0 // Immediate palette-buffer operations.
        case 60:
            return arguments.count >= 3 ? max(0, arguments[1]) * max(0, arguments[2]) + 1 : nil
        case 65:
            return arguments.count >= 5 ? max(0, arguments[3]) + max(0, arguments[4]) + 1 : nil
        case 66:
            return arguments.count >= 5 ? max(0, arguments[4]) + 1 : nil
        case 73:
            return arguments.count >= 5 ? max(0,arguments[3]) + max(0,arguments[4]) + 2 : nil
        case 72:
            return arguments.count >= 8 ? max(0, arguments[7]) + 1 : nil
        case 33: return HGSSMovePaletteTracks.duration33(args: arguments)
        case 34:
            guard arguments.count >= 5 else { return nil }
            let hold = arguments.count > 5 ? max(0, arguments[5]) : 0
            //24008: delay=args1, repeats=args2; the hold counter is consumed once, not reset.
            // Each direction takes peak steps of delay+1 frames plus two completion
            // callbacks (Spark's delay-1 cycle lasts 44 frames in the reference capture).
            return max(1, arguments[2]) * (2 * abs(arguments[4]) * (max(0, arguments[1]) + 1) + 4) + hold + 1
        case 68:
            guard arguments.count >= 4 else { return nil }
            let repeats = arguments.count > 4 ? max(0, arguments[4]) + 1 : 1
            return (4 * max(1, arguments[2]) * max(0, arguments[3]) + 1) * repeats + 1
        case 36: return HGSSMoveTaskVisuals.duration(taskID: id, args: arguments)
        case 52, 57:
            guard !arguments.isEmpty else { return nil }
            return max(0, arguments[0] & 65535) + 2
        case 78:
            // Move 425's capture resumes one frame after the requested count.
            return arguments.first == 0 ? 3 : max(0, arguments.first ?? 2) + 1
        default:
            return HGSSMoveTaskVisuals.duration(taskID: id, args: arguments)
                ?? HGSSMoveAffineTasks.duration(id: id, args: arguments)
                ?? HGSSMoveAssetNativeTasks.duration(taskID: id, args: arguments)
                ?? HGSSMoveMosaicTracks.duration(taskID: id, args: arguments)
                ?? HGSSMoveMimicTracks.duration(taskID: id)
                ?? HGSSMoveObjectWindowTracks.duration(taskID: id, args: arguments)
                ?? HGSSMoveIrisTracks.duration(taskID: id)
                ?? HGSSMoveSpiteTracks.duration(taskID: id)
                ?? HGSSMoveExtrasensoryTracks.duration(taskID: id)
                ?? HGSSMoveDestinyBondTracks.duration(taskID: id)
        }
    }

    // Original tables ov07_02234CC8 and ov07_02234D58; indices are battler-position types.
    private static let sixDirectionTable = [
        [255,1,255,255,255,255], [4,255,255,255,255,255], [255,255,255,3,255,1],
        [255,255,6,255,4,255], [255,255,255,1,255,2], [255,255,4,255,5,255]
    ]
    private static let fourDirectionTable = [
        [255,255,255,255,255,255], [255,255,255,255,255,255], [255,255,255,255,0,255],
        [255,255,255,255,255,1], [255,255,1,255,255,255], [255,255,255,0,255,255]
    ]
}
