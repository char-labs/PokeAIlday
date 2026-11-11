import CoreGraphics
import Foundation

/// The Pokémon-copy manager (root+0x13c), distinct from opcode79's asset sprites.
/// Source: overlay07 D874/DA74/DAA0/D4B0/F7F0/DAF4 and26F80/26F04.
struct HGSSMoveCloneTracks {
    enum Source: Equatable { case actor, target }
    struct Event {
        let frame: Int
        let opcode: Int
        let args: [Int]
        var nativeTask = false
    }
    struct Pose: Equatable {
        /// Original80x80 sprite centre, including Y-offset correction, in app pixels.
        let center: CGPoint
        let back: Bool
        var visible = true
        /// POKEPIC_VANISHED(attr6), distinct from temporary native40 visibility(attr14).
        var vanished = false
        var footDistanceDS: Double?
        var shadowHeightDS: Int?
    }
    struct Context {
        let actorIsPlayer: Bool
        let actor: Pose
        let target: Pose
        var targetIsActor = false
        var targetActorFacingYOffsetDS: Int?
        var randomSeed: UInt32 = 0
        func pose(_ source: Source) -> Pose { source == .actor ? actor : target }
    }
    struct Sample: Equatable {
        let slot: Int
        let source: Source
        let snapshotFrame: Int
        let snapshotPose: Pose
        let resourceIndex: Int
        var center: CGPoint
        var drawPriority = 100
        var bgPriority = 1
        var visible: Bool
        var objectWindow = false
        var paletteTone: Int?
        var pivot = CGPoint.zero
        var mosaicSize: CGSize?
        /// First screen line showing the copy; the reference capture shows the new copy torn this frame.
        var firstLine = 0
        var tintRGB555: Int?
        var tintAmount = 0.0
        var scale = CGSize(width: 1, height: 1)
        var animationTick = 0
        var blendAlphaA: Int?
        var blendAlphaB: Int?
    }
    static let fallingMosaicTearLine = 28
    struct Receipt {
        let samples: [Sample]
        let diagnostics: [String]
    }
    private struct ManagedShake {
        let event: Event
        let origin: CGPoint
        let animationTick: Int
    }
    private struct Clone {
        var sample: Sample
        var follows: Bool
        var taskStart: Int?
        var hideFrame: Int?
        var translucent = false
        var windowEvent: Event?
        var managedEvent: Event?
        var mimicStart: Int?
        var orbitStart: Int?
        var distortionStart: Int?
        var affineEvent: Event?
        var paletteEvent: Event?
        var mosaicEnabled = false
        var specialEvent: Event?
        var specialOrigin: CGPoint?
        var shakes: [ManagedShake] = []
        var additionalShakeDraws: [Sample] = []
    }

    /// Task75 ticks or runs its seeded sinking/window subtype. Counter is u8 in the source.
    static func duration(taskID: Int, args: [Int]) -> Int? {
        switch taskID {
        case 32: return HGSSMoveDestinyBondTracks.duration(taskID:32)
        case 55: return HGSSMoveHyperVoiceTracks.duration(taskID:55)
        case 56: return HGSSMoveSuperpowerTracks.duration
        case 59: return HGSSMoveTailGlowTracks.duration
        case 70: return HGSSMoveRolePlayTracks.duration
        default: break
        }
        if [17, 23, 26, 35, 63].contains(taskID) { return HGSSMoveManagedTasks.duration(taskID: taskID, args: args) }
        if taskID == 38 { return args.count >= 6 ? max(0, args[5] & 65535) + 2 : nil }
        if taskID == 75, (args.dropFirst(5).first ?? 0) != 0 { return HGSSMoveDarkVoidTracks.duration(args:args) }
        guard taskID == 75, args.count >= 5 else { return nil }
        if args[4] == 2 || args[4] == 3 { return 0 } // Doubles-only copies are hidden in singles.
        guard (0...255).contains(args[1]) else { return nil }
        return max(1, args[1])
    }

    /// Native tasks whose callback calls SpriteSystem_DrawSprites on the copy manager
    /// (root+0x138). Singles has no other pump (DAF4 creates one only in doubles), so
    /// a copy reaches OAM only while one of these tasks runs.
    /// The game LCG state the reference capture holds when the player's Dark Void starts: the low 24
    /// bits are fixed by the boot path, the top byte is the smallest one giving the captured threshold.
    /// The foe-side path draws no random numbers.
    private static let capturedDarkVoidSeed: UInt32 = 0x02B32A14
    private static let drawingTasks: Set<Int> = [7, 8, 11, 17, 21, 22, 23, 26, 32, 35, 38, 39, 55, 58, 59,
                                                 69, 70, 75, 78, 80, 81, 82, 83]
    static func isDrawn(tasks: [HGSSMoveScript.TaskEvent], at frame: Int) -> Bool {
        tasks.contains { task in
            guard !task.sprite, frame >= task.frame, frame <= task.frame + task.duration else { return false }
            // 2AE14 draws on its ten stepping callbacks only: not from the constructor and not on the
            // cleanup callback (move 102 capture: the copies show for task ages 1...10).
            if task.id == 58 { return frame > task.frame && frame < task.frame + task.duration }
            // The managed affine task does not draw on its cleanup callback either: the tinted copy of
            // move 50 is gone on that frame and the picture shows with its own palette fade.
            if task.id == 35 { return frame < task.frame + task.duration - 1 }
            // 3240 draws the copies only in its copy mode (selector bit 0x200).
            return drawingTasks.contains(task.id)
                || (task.id == 36 && !HGSSMoveManagedShakeTracks.slots(args: task.arguments).isEmpty)
        }
    }

    static func sample(events: [Event], at frame: Int, context: Context,
                       poseAtFrame: ((Int) -> Context)? = nil) -> Receipt {
        var clones: [Int: Clone] = [:], notes: [String] = []
        var alphaEvent: Event?
        var mosaicEvent: Event?
        func pose(_ source: Source, at time: Int) -> Pose {
            (poseAtFrame?(time) ?? context).pose(source)
        }
        func advance(to time: Int) {
            for slot in Array(clones.keys) {
                guard var clone = clones[slot] else { continue }
                if clone.translucent, let event = alphaEvent {
                    let age = max(0,time - event.frame)
                    switch event.opcode {
                    case 32:
                        let actor = pose(.actor,at:event.frame)
                        if let alpha = HGSSMoveDestinyBondTracks.frames(taskID:32,at:age,
                            actorFootDistanceDS:actor.footDistanceDS,actorShadowHeightDS:actor.shadowHeightDS ?? 0)?.first {
                            clone.sample.blendAlphaA = alpha.alphaA; clone.sample.blendAlphaB = alpha.alphaB
                        }
                    case 55:
                        if let alpha = HGSSMoveHyperVoiceTracks.sample(taskID:55,at:age) {
                            clone.sample.blendAlphaA = alpha.alphaA; clone.sample.blendAlphaB = alpha.alphaB
                        }
                    case 59:
                        clone.sample.blendAlphaA = 8; clone.sample.blendAlphaB = 8
                    default: break
                    }
                }
                if clone.translucent, let event = alphaEvent, [17, 23, 26].contains(event.opcode),
                   let managed = HGSSMoveManagedTasks.frames(taskID:event.opcode,args:event.args,at:time - event.frame).first {
                    clone.sample.blendAlphaA = managed.blendAlphaA; clone.sample.blendAlphaB = managed.blendAlphaB
                }
                if clone.translucent, let event = alphaEvent, ![17, 23, 26, 32, 55, 59, 70].contains(event.opcode) {
                    let a = event.args, steps = event.opcode == 35 ? 0 : max(0, a[5] & 65535)
                    // Task 38 steps on the frame it is created; the display shows that from the next frame.
                    let age = min(steps, max(0, time - event.frame) + (event.opcode == 38 && time > event.frame ? 1 : 0))
                    func coefficient(_ start: Int, _ end: Int) -> Int {
                        guard steps > 0 else { return max(0, start) }
                        let delta = HGSSMoveFixedMath.increment(delta: end - start, count: steps)
                        return max(0, (start * 4096 + delta * age) >> 12)
                    }
                    clone.sample.blendAlphaA = event.opcode == 35 ? a[1] : coefficient(a[1], a[2])
                    clone.sample.blendAlphaB = event.opcode == 35 ? 16 - a[1] : coefficient(a[3], a[4])
                }
                if clone.follows { clone.sample.center = pose(clone.sample.source, at: time).center }
                if let event = clone.specialEvent {
                    let age = max(0,time - event.frame)
                    switch event.opcode {
                    case 75:
                        let origin = clone.specialOrigin ?? clone.sample.snapshotPose.center
                        // The player-side capture shows every sink step one tick after the callback count gives
                        // (steps at ticks 36, 41, 44, 51 and from 69 for a task created at 28).
                        let sinkAge = context.actorIsPlayer ? max(0,age - 1) : age
                        if let value = HGSSMoveDarkVoidTracks.sample(args:event.args,at:sinkAge,originalCenter:origin,seed:context.actorIsPlayer ? Self.capturedDarkVoidSeed : context.randomSeed) {
                            clone.sample.center = CGPoint(x:origin.x + value.offset.x,y:origin.y + value.offset.y)
                            clone.sample.visible = value.visible && age < (HGSSMoveDarkVoidTracks.duration(args:event.args) ?? 0) - 1
                            clone.sample.animationTick = max(0,min(age + 1,(HGSSMoveDarkVoidTracks.duration(args:event.args) ?? 1) - 1))
                        }
                    case 32:
                        let actor = pose(.actor,at:event.frame)
                        if let value = HGSSMoveDestinyBondTracks.frames(taskID:32,at:age,
                            actorFootDistanceDS:actor.footDistanceDS,actorShadowHeightDS:actor.shadowHeightDS ?? 0)?.first(where: { $0.slot == slot }) {
                            let origin = pose(clone.sample.source,at:event.frame).center
                            clone.sample.center = CGPoint(x:origin.x + value.offsetDS.x * 2,y:origin.y + value.offsetDS.y * 2)
                            clone.sample.scale = value.scale; clone.sample.pivot = CGPoint(x:value.pivotDS.x * 2,y:value.pivotDS.y * 2)
                            clone.sample.visible = value.visible; clone.sample.tintRGB555 = 0
                            clone.sample.tintAmount = Double(value.paletteBlackAmount) / 16
                            clone.sample.drawPriority = value.drawPriority; clone.sample.bgPriority = value.bgPriority
                        } else { notes.append("Destiny Bond clone requires source FAA0 metadata") }
                    case 55:
                        if let value = HGSSMoveHyperVoiceTracks.sample(taskID:55,at:age) {
                            clone.sample.animationTick = value.animationTick
                        }
                    case 56:
                        if let value = HGSSMoveSuperpowerTracks.frame(at:min(age,HGSSMoveSuperpowerTracks.duration - 1)) {
                            clone.sample.scale = value.cloneScale
                        }
                    case 59:
                        if let value = HGSSMoveTailGlowTracks.frame(at:min(max(0,age - 1),HGSSMoveTailGlowTracks.duration - 1)), value.cloneOffsets.indices.contains(slot) {
                            let origin = pose(clone.sample.source,at:event.frame).center, offset = value.cloneOffsets[slot]
                            clone.sample.center = CGPoint(x:origin.x + offset.x,y:origin.y + offset.y)
                            clone.sample.paletteTone = value.paletteTone; clone.sample.bgPriority = value.bgPriority
                        }
                    case 70:
                        if let yOffset = context.targetActorFacingYOffsetDS {
                            if let value = HGSSMoveRolePlayTracks.frame(at:min(age,HGSSMoveRolePlayTracks.duration - 1),
                                actorIsPlayer:context.actorIsPlayer,actorCenter:pose(.actor,at:event.frame).center,targetActorFacingYOffsetDS:yOffset) {
                                if slot == 0 {
                                    clone.sample.center = value.clone0Center; clone.sample.scale = value.clone0Scale
                                    clone.sample.visible = value.clone0Visible; clone.sample.bgPriority = value.clone0BGPriority
                                    clone.sample.drawPriority = 0; clone.sample.tintRGB555 = 32767
                                    clone.sample.tintAmount = Double(value.clone0PaletteAmount) / 16
                                } else if slot == 2 {
                                    clone.sample.tintRGB555 = 32767; clone.sample.tintAmount = Double(value.clone2PaletteAmount) / 16
                                }
                            }
                        } else { notes.append("Role Play clone requires target actor-facing picture Y-offset") }
                    default: break
                    }
                }

                if let start = clone.taskStart {
                    let end = clone.hideFrame ?? time + 1
                    clone.sample.animationTick = max(0, min(time, end - 1) - start + 1)
                }
                if let event = clone.managedEvent,
                   let managed = HGSSMoveManagedTasks.frames(taskID:event.opcode,args:event.args,at:time - event.frame,attackerIsPlayer:context.actorIsPlayer).first(where: { $0.slot == slot }) {
                    if let scale = managed.scale { clone.sample.scale = scale }
                    if let offset = managed.offset {
                        let source = managed.sourceActor.map { $0 ? Source.actor : .target } ?? clone.sample.source
                        let origin = pose(source, at: event.frame).center
                        clone.sample.center = CGPoint(x: origin.x + offset.x, y: origin.y + offset.y)
                    }
                    if let hidden = managed.hidden { clone.sample.visible = !hidden }
                }
                if let start = clone.mimicStart {
                    let target = pose(.target, at: time)
                    if let mimic = HGSSMoveMimicTracks.frames(taskID: 58, at: time - start, attackerIsPlayer: context.actorIsPlayer,
                        targetFootDistanceDS: target.footDistanceDS, targetShadowHeightDS: target.shadowHeightDS ?? 0)?.first(where: { $0.slot == slot }) {
                        if let scale = mimic.scale { clone.sample.scale = scale }
                        if let y = mimic.yOffsetDS { clone.sample.center = CGPoint(x: target.center.x, y: target.center.y + CGFloat(y * 2)) }
                        if let visible = mimic.visible { clone.sample.visible = visible }
                        clone.sample.drawPriority = mimic.drawPriority; clone.sample.animationTick = mimic.animationTick
                    } else { notes.append("Mimic source picture alignment unavailable") }
                }
                if let start = clone.orbitStart,
                   let orbit = HGSSMoveManagedTasks.frames(taskID: 8, args: [], at: time - start, attackerIsPlayer: context.actorIsPlayer).first(where: { $0.slot == slot }) {
                    let origin = pose(.actor, at: start).center, offset = orbit.offset ?? .zero
                    clone.sample.center = CGPoint(x: origin.x + offset.x, y: origin.y + offset.y)
                    clone.sample.visible = orbit.hidden != true
                    clone.sample.blendAlphaA = orbit.blendAlphaA; clone.sample.blendAlphaB = orbit.blendAlphaB
                }
                if let start = clone.distortionStart {
                    // The constructor prepares the copy. The next callback publishes it.
                    if time < start + 14 { clone.sample.visible = time > start }
                    let distortion = HGSSMoveCloneDistortion.frame(at: time - start - 1)
                    clone.sample.scale = distortion.scale
                    let origin = pose(clone.sample.source, at: start).center
                    clone.sample.center = CGPoint(x: origin.x + distortion.offset.x, y: origin.y + distortion.offset.y)
                    clone.sample.blendAlphaA = distortion.alphaA; clone.sample.blendAlphaB = distortion.alphaB
                }
                if let event = clone.affineEvent {
                    let age = time - event.frame
                    if let duration = HGSSMoveManagedTasks.duration(taskID: 35, args: event.args), age < duration {
                        // The constructor does not submit the copy; `isDrawn` covers retirement.
                        clone.sample.visible = age > 0
                    }
                    let source: Source = event.args[0] == 0 ? .actor : .target
                    let origin = pose(source, at: event.frame)
                    if let affine = HGSSMoveManagedTasks.frame(taskID: 35, args: event.args, at: time - event.frame, sourceFootDistanceDS: origin.footDistanceDS) {
                        if let scale = affine.scale { clone.sample.scale = scale }
                        let offset = affine.offset ?? .zero
                        clone.sample.center = CGPoint(x: origin.center.x + offset.x, y: origin.center.y + offset.y)
                        notes += affine.diagnostics
                    }
                }
                if let event = clone.paletteEvent,
                   let palette = HGSSMoveManagedTasks.frame(taskID: 63, args: event.args, at: time - event.frame) {
                    clone.sample.tintRGB555 = palette.tintRGB555; clone.sample.tintAmount = palette.tintAmount
                }
                // The first queued update follows the constructor before OBJ is displayed.
                if clone.mosaicEnabled, let event = mosaicEvent,
                   let mosaic = HGSSMoveMosaicTracks.sample(taskID: 69, args: event.args, at: time - event.frame + 1) {
                    clone.sample.mosaicSize = CGSize(width: mosaic.width, height: mosaic.height)
                }
                // The rising task's cleanup frame is captured without the copy (move 144).
                if clone.mosaicEnabled, let event = mosaicEvent, Int(Int16(truncatingIfNeeded: event.args[1])) > 0,
                   let duration = HGSSMoveMosaicTracks.duration(taskID: 69, args: event.args),
                   time - event.frame + 1 == duration { clone.sample.visible = false }
                // A falling task's first frame is captured with the new copy only from line 28 down (move 144).
                clone.sample.firstLine = 0
                if clone.mosaicEnabled, let event = mosaicEvent, Int(Int16(truncatingIfNeeded: event.args[1])) < 0,
                   time == event.frame { clone.sample.firstLine = Self.fallingMosaicTearLine }
                if let event = clone.windowEvent,
                   let window = HGSSMoveObjectWindowTracks.sample(taskID:event.opcode,args:event.args,at:time - event.frame) {
                    if window.clonesHidden { clone.sample.visible = false }
                    clone.sample.animationTick = window.animationTick
                }
                clone.additionalShakeDraws.removeAll(keepingCapacity: true)
                var drewShake = false
                for state in clone.shakes {
                    let age = time - state.event.frame
                    guard let shake = HGSSMoveManagedShakeTracks.sample(args: state.event.args, at: age) else { continue }
                    // Each native callback submits its own pose even when both use the same packed slot.
                    if drewShake, clone.sample.visible { clone.additionalShakeDraws.append(clone.sample) }
                    clone.sample.center = CGPoint(x: state.origin.x + shake.offset.x, y: state.origin.y + shake.offset.y)
                    clone.sample.animationTick = state.animationTick + shake.animationTicks
                    drewShake = true
                }
                if !drewShake, let last = clone.shakes.last, time > last.event.frame { clone.sample.center = last.origin }
                if let end = clone.hideFrame, time >= end {
                    clone.sample.visible = false
                    clone.taskStart = nil; clone.hideFrame = nil
                }
                clones[slot] = clone
            }
        }
        // Script teardown (59/60) drops the copies before the same main tick's OAM build (move 425 capture).
        func visibleFrame(_ event: Event) -> Int { !event.nativeTask && [59, 60].contains(event.opcode) ? event.frame - 1 : event.frame }
        for (_, event) in events.enumerated().filter({ visibleFrame($0.element) <= frame }).sorted(by: {
            $0.element.frame == $1.element.frame ? $0.offset < $1.offset : $0.element.frame < $1.element.frame
        }) {
            advance(to: event.frame)
            let args = event.args
            if event.nativeTask {
                if event.opcode == 7 || event.opcode == 22 {
                    // GhostTracks renders these same source slots; do not also submit static copies.
                    for slot in 0..<(event.opcode == 7 ? 4 : 3) { clones.removeValue(forKey: slot) }
                    continue
                }
                if event.opcode == 36 {
                    for slot in HGSSMoveManagedShakeTracks.slots(args:args) {
                        guard var clone = clones[slot] else { continue }
                        clone.shakes.append(.init(event: event, origin: clone.sample.center,
                            animationTick: clone.sample.animationTick))
                        clones[slot] = clone
                    }
                    advance(to:event.frame); continue
                }
                if [32,55,56,59,70].contains(event.opcode) {
                    if event.opcode != 56 { alphaEvent = event }
                    let selected: [Int]
                    switch event.opcode {
                    case 32: selected = [0,1,2,3]
                    case 55,59: selected = [0,1]
                    case 56: selected = [0]
                    default: selected = [0,2]
                    }
                    for slot in selected where clones[slot] != nil {
                        clones[slot]?.specialEvent = event
                        if event.opcode != 56 { clones[slot]?.translucent = true }
                    }
                    if event.opcode == 55 || event.opcode == 56 {
                        clones[0]?.sample.objectWindow = true
                        clones[0]?.translucent = false
                    }
                    advance(to:event.frame); continue
                }
                if (80...83).contains(event.opcode), HGSSMoveObjectWindowTracks.duration(taskID:event.opcode,args:args) != nil {
                    clones[0]?.sample.bgPriority = 2; clones[1]?.sample.bgPriority = 2
                    clones[1]?.sample.objectWindow = true; clones[2]?.sample.visible = false
                    for slot in 0..<3 { clones[slot]?.windowEvent = event }
                    advance(to:event.frame); continue
                }
                if [17, 23, 26].contains(event.opcode) {
                    alphaEvent = event; clones[0]?.translucent = true; clones[0]?.managedEvent = event
                    advance(to:event.frame); continue
                }
                if event.opcode == 58 {
                    for slot in 0..<3 { clones[slot]?.mimicStart = event.frame }
                    advance(to: event.frame); continue
                }
                if event.opcode == 69, args.count >= 4 {
                    mosaicEvent = event; clones[args[0]]?.mosaicEnabled = true
                    advance(to: event.frame); continue
                }
                if event.opcode == 8 {
                    for slot in 0..<2 { clones[slot]?.orbitStart = event.frame }
                    advance(to: event.frame); continue
                }
                if event.opcode == 35, args.count >= 8 {
                    alphaEvent = event
                    if clones[args[7]] != nil {
                        clones[args[7]]?.affineEvent = event; clones[args[7]]?.translucent = true
                        clones[args[7]]?.sample.drawPriority = 100; clones[args[7]]?.sample.bgPriority = 1
                    } else { notes.append("Managed affine references missing clone") }
                    advance(to: event.frame); continue
                }
                if event.opcode == 63, args.count >= 6, args[0] & 30 != 0, let first = clones[0] {
                    //323FC packs selected entries from slot0;25838 fades its first palette.
                    for slot in Array(clones.keys) where clones[slot]?.sample.resourceIndex == first.sample.resourceIndex && clones[slot]?.sample.source == first.sample.source {
                        clones[slot]?.paletteEvent = event
                    }
                    advance(to: event.frame); continue
                }
                if event.opcode == 11 {
                    if clones[0] != nil {
                        clones[0]?.distortionStart = event.frame
                        clones[0]?.sample.drawPriority = 100; clones[0]?.sample.bgPriority = 1
                    } else { notes.append("Clone task11 references missing slot0") }
                    advance(to: event.frame)
                    continue
                }
                if event.opcode == 38, args.count >= 6 {
                    alphaEvent = event
                    for slot in Array(clones.keys) where args[0] & (1 << slot) != 0 { clones[slot]?.translucent = true }
                    advance(to: event.frame)
                    continue
                }
                guard event.opcode == 75 else { continue }
                guard let duration = duration(taskID: 75, args: args) else {
                    notes.append("Unimplemented clone task75 subtype"); continue
                }
                guard var clone = clones[args[0]] else { notes.append("Clone task75 references missing slot \(args[0])"); continue }
                if args[2] != 255 {
                    guard (0...3).contains(args[2]) else { notes.append("Invalid clone BG priority selector"); continue }
                    clone.sample.bgPriority = [0, 1, 3, 1][args[2]]
                }
                if args[3] != 255 { clone.sample.drawPriority = args[3] }
                if duration == 0 { clone.sample.visible = false }
                else {
                    if (args.dropFirst(5).first ?? 0) != 0 {
                        clone.specialEvent = event; clone.specialOrigin = clone.sample.center
                    }
                    clone.taskStart = event.frame
                    // The copy is still drawn on its last counter callback (move 461 tick 111).
                    clone.hideFrame = event.frame + duration
                }
                clones[args[0]] = clone
                continue
            }
            switch event.opcode {
            case 56, 59: clones.removeAll()
            case 58:
                guard args.count == 4, (0..<5).contains(args[2]) else { notes.append("Invalid clone creation"); continue }
                let source: Source
                switch args[0] {
                case 0, 2: source = .actor
                case 1, 3: source = context.targetIsActor ? .actor : .target
                // D3CC: absent position types4/5 fall back to battler0 in singles.
                case 4, 6, 7: source = context.actorIsPlayer ? .actor : .target
                case 5: source = context.actorIsPlayer ? .target : .actor
                default: notes.append("Unimplemented clone battler selector \(args[0])"); continue
                }
                let snapshot = pose(source, at: event.frame)
                if clones[args[2]] != nil { notes.append("Clone slot \(args[2]) replaced without deletion") }
                clones[args[2]] = Clone(sample: Sample(slot: args[2], source: source,
                    snapshotFrame: event.frame, snapshotPose: snapshot, resourceIndex: args[3],
                    center: snapshot.center, visible: !snapshot.vanished), follows: args[1] == 1)
            case 60:
                if let slot = args.first { clones.removeValue(forKey: slot) }
            case 61:
                if let slot = args.first { clones[slot]?.follows = false }
            case 83:
                // DCA8 clears the auxiliary draw task flag. No such pump is created in singles.
                break
            case 81:
                if args.count == 2 { clones[args[0]]?.sample.visible = args[1] != 0 }
            case 82:
                // DAF4 clears drawFlag before its doubles-only priority/draw task branch.
                if args.count == 3 { clones[args[2]]?.sample.visible = false }
            default: break
            }
        }
        advance(to: frame)
        // Reference capture (Odor Sleuth): a pose submitted by an earlier callback
        // is composited in front of every copy, the last pose behind the other copies.
        return Receipt(samples: clones.values.flatMap { clone -> [Sample] in
            guard !clone.additionalShakeDraws.isEmpty else { return [clone.sample] }
            var last = clone.sample
            last.drawPriority += 1
            return [last] + clone.additionalShakeDraws.reversed()
        }
            .sorted { $0.slot < $1.slot }, diagnostics: Array(Set(notes)).sorted())
    }
}
