import AppKit
import Foundation

/// One immutable presentation receipt. Seeking or drawing cannot consume PP or combat RNG.
@MainActor
struct HGSSOriginalMovePlayback {
    private struct CameraEvent {
        let frame: Int
        let camera: HGSSParticleCamera.State
    }
    let script: HGSSMoveScript.Playback
    let motion: HGSSParticleSimulation.Timeline
    let programs: [Int: HGSSOriginalMoveEffects.Program]
    let spriteCatalog: HGSSMoveSpriteEffects?
    let backgroundCatalog: HGSSMoveBackgrounds?
    let targetIsActor: Bool
    let actorPoint: CGPoint
    let targetPoint: CGPoint
    let actorShadowHeightDS: Int?
    let targetShadowHeightDS: Int?
    let actorPicturePoint: CGPoint
    let targetPicturePoint: CGPoint
    let actorIsPlayer: Bool
    let actorDex: Int?
    let targetDex: Int?
    let actorFootDistanceDS: Double?
    let targetFootDistanceDS: Double?
    let movePower: Int?
    let sourceScriptID: Int
    let diagnostics: [String]
    private let cameraTracks: [String: [CameraEvent]]
    var duration: Int { max(1, script.duration, motion.duration) }

    private final class Box: NSObject {
        let key: String
        let value: HGSSOriginalMovePlayback
        init(key: String, value: HGSSOriginalMovePlayback) { self.key = key; self.value = value }
    }
    private static let cache: NSCache<NSString, Box> = {
        let result = NSCache<NSString, Box>()
        result.countLimit = 6
        result.totalCostLimit = 32 * 1024 * 1024
        return result
    }()
    private static var spriteCatalogs: [String: HGSSMoveSpriteEffects] = [:]
    private static var backgroundCatalogs: [String: HGSSMoveBackgrounds] = [:]
    private static var timingCatalogs: [String: HGSSMoveTimingCatalog] = [:]
    // Retain the active receipt even when larger than the opportunistic cache budget.
    private static var current: Box?

    static func cached(moveID: Int, battleAnimationID: Int? = nil, actorIsPlayer: Bool = true, animationVariant: Int = 0,
                       actorPoint: CGPoint? = nil, targetPoint: CGPoint? = nil,
                       actorFootDistanceDS: Double? = nil, targetFootDistanceDS: Double? = nil, movePower: Int? = nil,
                       actorPicturePoint: CGPoint? = nil, targetPicturePoint: CGPoint? = nil,
                       actorShadowHeightDS: Int? = nil, targetShadowHeightDS: Int? = nil,
                       actorDex: Int? = nil, targetDex: Int? = nil, particleSeed: UInt32 = 1, bundle: Bundle = .main) -> Self? {
        let actor = actorPoint ?? (actorIsPlayer ? HGSSBattleLayout.playerTarget : HGSSBattleLayout.opponentTarget)
        let target = targetPoint ?? (actorIsPlayer ? HGSSBattleLayout.opponentTarget : HGSSBattleLayout.playerTarget)
        let key = "common:\(particleSeed):\(String(describing: battleAnimationID)):\(bundle.bundlePath):\(moveID):\(actorIsPlayer):\(animationVariant):\(actor):\(target):\(String(describing: actorFootDistanceDS)):\(String(describing: targetFootDistanceDS)):\(String(describing: movePower)):\(String(describing: actorPicturePoint)):\(String(describing: targetPicturePoint)):\(String(describing: actorShadowHeightDS)):\(String(describing: targetShadowHeightDS)):\(String(describing: actorDex)):\(String(describing: targetDex))"
        if let current, current.key == key { return current.value }
        if let hit = cache.object(forKey: key as NSString) { current = hit; return hit.value }
        // C01C/34C64 redirects Secret Power to Needle Arm on the app's fixed GRASS terrain2.
        let sourceScriptID = moveID == 290 ? 302 : moveID
        guard let catalog = HGSSOriginalMoveEffects.loadCached(bundle: bundle) else { return nil }
        let selectedSource = battleAnimationID.map { HGSSCommonBattleAnimations.load(bundle: bundle)?.scripts[String($0)] }
            ?? catalog.scripts?[String(sourceScriptID)]
        guard let source = selectedSource else { return nil }
        if spriteCatalogs[bundle.bundlePath] == nil { spriteCatalogs[bundle.bundlePath] = HGSSMoveSpriteEffects.load(bundle: bundle) }
        if backgroundCatalogs[bundle.bundlePath] == nil { backgroundCatalogs[bundle.bundlePath] = HGSSMoveBackgrounds.load(bundle: bundle) }
        if timingCatalogs[bundle.bundlePath] == nil { timingCatalogs[bundle.bundlePath] = HGSSMoveTimingCatalog.load(bundle:bundle) }
        let value = Self(source: source, sourceScriptID: sourceScriptID, catalog: catalog, spriteCatalog: spriteCatalogs[bundle.bundlePath], backgroundCatalog: backgroundCatalogs[bundle.bundlePath],
            actorIsPlayer: actorIsPlayer, animationVariant: animationVariant,
            actorPoint: actor, targetPoint: source.targetsActor ? actor : target,
            actorFootDistanceDS: actorFootDistanceDS, targetFootDistanceDS: source.targetsActor ? actorFootDistanceDS : targetFootDistanceDS, movePower: movePower,
            actorPicturePoint: actorPicturePoint ?? actor, targetPicturePoint: source.targetsActor ? (actorPicturePoint ?? actor) : (targetPicturePoint ?? target),
            actorShadowHeightDS: actorShadowHeightDS, targetShadowHeightDS: source.targetsActor ? actorShadowHeightDS : targetShadowHeightDS,
            actorDex:actorDex,targetDex:source.targetsActor ? actorDex : targetDex,particleSeed:particleSeed,timingCatalog:timingCatalogs[bundle.bundlePath])
        let box = Box(key: key, value: value)
        cache.setObject(box, forKey: key as NSString, cost: value.motion.frames.reduce(0) { $0 + $1.count * 192 })
        current = box
        return value
    }

    private init(source: HGSSMoveScript, sourceScriptID: Int, catalog: HGSSOriginalMoveEffects, spriteCatalog: HGSSMoveSpriteEffects?, backgroundCatalog: HGSSMoveBackgrounds?,
                 actorIsPlayer: Bool, animationVariant: Int, actorPoint: CGPoint, targetPoint: CGPoint,
                 actorFootDistanceDS: Double?, targetFootDistanceDS: Double?, movePower: Int?, actorPicturePoint: CGPoint, targetPicturePoint: CGPoint, actorShadowHeightDS: Int?, targetShadowHeightDS: Int?, actorDex: Int?, targetDex: Int?, particleSeed: UInt32, timingCatalog: HGSSMoveTimingCatalog?) {
        self.actorDex = actorDex; self.targetDex = targetDex
        self.sourceScriptID = sourceScriptID
        self.actorShadowHeightDS = actorShadowHeightDS; self.targetShadowHeightDS = targetShadowHeightDS
        self.actorPicturePoint = actorPicturePoint; self.targetPicturePoint = targetPicturePoint
        self.actorFootDistanceDS = actorFootDistanceDS; self.targetFootDistanceDS = targetFootDistanceDS; self.movePower = movePower
        self.spriteCatalog = spriteCatalog; self.backgroundCatalog = backgroundCatalog; targetIsActor = source.targetsActor
        self.actorPoint = actorPoint; self.targetPoint = targetPoint; self.actorIsPlayer = actorIsPlayer
        let programs = Dictionary(uniqueKeysWithValues: catalog.programs.compactMap { key, value in Int(key).map { ($0, value) } })
        let script = source.playback(programs: catalog.programs,
            context: HGSSMoveScript.Context(attackerIsPlayer: actorIsPlayer, animationFlags: animationVariant,
                targetIsActor: source.targetsActor, actorFootDistanceDS: actorFootDistanceDS, targetFootDistanceDS: targetFootDistanceDS), spriteDuration: { task in
                guard let resource = spriteCatalog?.resource(for: task.spriteResources) else { return nil }
                return HGSSMoveSpriteTracks.duration(for: task, animationDuration: resource.duration(), sequenceDuration: { resource.duration(sequence: $0) })
            }, backgroundTiming: HGSSMoveBackgrounds.timing, soundDuration: timingCatalog.map { timing in
                { id in timing.soundDuration(id: id) }
            }, soundPlayer: timingCatalog.map { timing in
                { id in timing.soundPlayer(id: id) }
            }, cryDuration: timingCatalog.map { timing in
                { mode in
                    guard let actorDex else { return nil }
                    return timing.cryDuration(dex: actorDex, mode: mode)
                }
            }, particleCompletion: { prefix in
                Self.simulate(script: prefix, programs: programs, actorIsPlayer: actorIsPlayer,
                    targetIsActor: source.targetsActor, particleSeed: particleSeed).motion.emitterEndFrames
            })
        self.script = script
        self.programs = programs
        var notes = script.diagnostics
        for task in script.tasks where [15, 28].contains(task.id) {
            notes += HGSSMoveTaskVisuals.frame(tasks: [task], at: task.frame + 1,
                attackerIsPlayer: actorIsPlayer, targetIsActor: source.targetsActor,
                actorPoint: actorPicturePoint, targetPoint: targetPicturePoint, actorFootDistanceDS: actorFootDistanceDS,
                targetFootDistanceDS: targetFootDistanceDS, movePower: movePower, actorShadowHeightDS: actorShadowHeightDS, targetShadowHeightDS: targetShadowHeightDS).diagnostics
        }
        let cloneContext = HGSSMoveCloneTracks.Context(actorIsPlayer: actorIsPlayer,
            actor: .init(center: actorPoint, back: actorIsPlayer, footDistanceDS: actorFootDistanceDS),
            target: .init(center: targetPoint, back: source.targetsActor ? actorIsPlayer : !actorIsPlayer, footDistanceDS: targetFootDistanceDS), targetIsActor: source.targetsActor)
        notes += HGSSMoveCloneTracks.sample(events: script.clones, at: script.duration, context: cloneContext).diagnostics
        if script.clones.contains(where: { $0.opcode == 58 && !$0.nativeTask }) {
            notes.append("Pokémon clone palette snapshot not frame-validated")
        }
        let rendered = Self.simulate(script: script, programs: programs, actorIsPlayer: actorIsPlayer, targetIsActor: source.targetsActor, particleSeed: particleSeed)
        motion = rendered.motion
        cameraTracks = rendered.tracks
        diagnostics = Array(Set(notes + rendered.notes + rendered.motion.diagnostics)).sorted()
    }

    private static func simulate(script: HGSSMoveScript.Playback, programs: [Int: HGSSOriginalMoveEffects.Program],
                                 actorIsPlayer: Bool, targetIsActor: Bool, particleSeed: UInt32) -> (motion: HGSSParticleSimulation.Timeline, tracks: [String: [CameraEvent]], notes: [String]) {
        var notes: [String] = []
        var cameras: [String: HGSSParticleCamera.State] = [:]
        var tracks: [String: [CameraEvent]] = [:]
        let instances = script.emitters.map { event in
            HGSSParticleSimulation.EmitterInstance(programIndex: event.resourceIndex, managerSlot: event.slot,
                managerGeneration: event.managerGeneration, managerOrder: event.managerOrder, emitterIndex: event.emitterIndex, startFrame: event.frame,
                positionMode: event.positionMode, destroyFrame: event.stopFrame)
        }
        let motion = HGSSParticleSimulation.simulate(programs: programs, instances: instances, seed: particleSeed) { index, localFrame, state in
            guard script.emitters.indices.contains(index) else { return }
            let event = script.emitters[index]
            guard let program = programs[event.resourceIndex], program.emitters.indices.contains(event.emitterIndex) else { return }
            let emitter = program.emitters[event.emitterIndex]
            let projection = HGSSParticleProjection(perspective: event.projectionType == 0)
            let actorRole = actorIsPlayer ? 0 : 1, targetRole = targetIsActor ? actorRole : (actorIsPlayer ? 1 : 0)
            //31B90 copies absolute SPL table positions. The independently animated
            //2D Pokepic and its NARC height must not shift SPA anchors or camera look-at.
            guard let actor = projection.variantPosition(role: actorRole, variant: 0),
                  let target = projection.variantPosition(role: targetRole, variant: 0) else { return }
            let actorVariants = Dictionary(uniqueKeysWithValues: (0..<12).compactMap { variant in
                projection.variantPosition(role: actorRole, variant: variant).map { (variant, $0) }
            })
            let targetVariants = Dictionary(uniqueKeysWithValues: (0..<12).compactMap { variant in
                projection.variantPosition(role: targetRole, variant: variant).map { (variant, $0) }
            })
            if localFrame == 0 {
                let manager = "\(event.slot):\(event.managerGeneration)"
                var camera = cameras[manager] ?? .neutral
                // Source63 flips camera up at each creation, not the emission axis.
                if event.mirrorY { camera.up.y = -camera.up.y }
                if event.positionMode == 17 {
                    let context = HGSSParticleCallback.Context(actorWorld: actor, targetWorld: target, actorIsPlayer: actorIsPlayer,
                        targetIsActor: targetIsActor, actorVariants: actorVariants, targetVariants: targetVariants)
                    let configuration = HGSSParticleCallback.configure(emitter: emitter, blocks: event.callback, context: context, state: state)
                    state = configuration.state
                    notes += configuration.diagnostics
                    let view = HGSSParticleCamera.configuration(selector: configuration.cameraSelector,
                        arguments: configuration.cameraArguments, actorIsPlayer: actorIsPlayer,
                        actorWorld: actor, targetWorld: target, actorLookAt: actorVariants[10], targetLookAt: targetVariants[10], previous: camera)
                    camera = view.state; notes += view.diagnostics
                } else {
                    if let placement = projection.initialPlacement(mode: event.positionMode,
                        actor: actor, target: target, actorIsPlayer: actorIsPlayer,
                        basePosition: HGSSParticleSimulation.Vector(emitter.basePosition), blocks: event.callback,
                        existingConvergence: emitter.behaviors.first(where: { $0[0] == 29 }).map { HGSSParticleSimulation.Vector(Array($0[1...3])) },
                        existingMagnet: emitter.behaviors.first(where: { $0[0] == 26 }).map { HGSSParticleSimulation.Vector(Array($0[1...3])) }) {
                        state.position = placement.origin
                        if let axis = placement.axis { state.axis = axis }
                        if let kind = placement.behaviorKind, let target = placement.behaviorTarget { state.behaviorTargets[kind] = target }
                        notes += placement.diagnostics
                    } else { notes.append("Unresolved emitter placement \(event.positionMode)") }
                    let view = HGSSParticleCamera.initializer(mode: event.positionMode, actorIsPlayer: actorIsPlayer, previous: camera)
                    camera = view.state; notes += view.diagnostics
                }
                cameras[manager] = camera
                tracks[manager, default: []].append(CameraEvent(frame: event.frame, camera: camera))
            }
            for task in script.tasks where task.emitterEventIndex == index {
                if [65, 66, 72, 73].contains(task.id),
                   let duration = HGSSMoveScript.taskDuration(id: task.id, arguments: task.arguments),
                   //26698 advances the orbit once during construction, before its first callback.
                   event.frame + localFrame >= task.frame + duration - (task.id == 72 ? 1 : 0) - (task.id == 65 && task.arguments.count > 7 ? min(max(0, task.arguments[4]), (task.arguments[7] >> 16) & 0xffff) : 0) {
                    state.deleteAtOldestParticleEnd = true
                }
                if let position = task.emitterPosition(at: event.frame + localFrame,
                    actor: actor, target: target, attackerIsPlayer: actorIsPlayer) {
                    let previousZ = state.position.z
                    state.position = position + HGSSParticleSimulation.Vector(emitter.basePosition)
                    //260F8/2647C/26698 write only emitter x/y; z stays as placed at creation.
                    state.position.z = previousZ
                }
            }
        }
        return (motion, tracks, notes)
    }

    /// Managed sprites use21F80/31A20 fixed coordinates or31FA0 raw Pokepic
    /// coordinates. Neither family uses SPL world anchors or opaque foot rows.
    func spritePoints(taskID: Int) -> (actor: CGPoint,target: CGPoint) {
        let fixedActor = actorIsPlayer ? CGPoint(x:128,y:224) : CGPoint(x:384,y:96)
        let fixedTarget = targetIsActor ? fixedActor : (actorIsPlayer ? CGPoint(x:384,y:96) : CGPoint(x:128,y:224))
        if [5,6,7,10,12,15,17,24].contains(taskID) { return (actorPicturePoint,targetPicturePoint) }
        if taskID == 23 { return (CGPoint(x:actorPicturePoint.x,y:fixedActor.y),fixedTarget) }
        return (fixedActor,fixedTarget)
    }

    /// The strike of a charged Fly/Dig/Dive/Bounce/Shadow Force starts on a hidden attacker: its script's first
    /// actor visibility command (native task 40, Func_HideBattler) shows it again rather than hiding it.
    var actorStartsHidden: Bool {
        let first = script.tasks.filter { !$0.sprite && $0.id == 40 && $0.arguments.count >= 2 && $0.arguments[0] & 2 != 0 }
            .min { $0.frame < $1.frame }
        return first?.arguments[1] == 0
    }

    func visualFrame(at frame: Int, reducedMotion: Bool = false) -> HGSSMoveTaskVisuals.Frame {
        let chained = [263, 378].contains(sourceScriptID) && !reducedMotion
        let affine = chained ? script.tasks.filter { !$0.sprite && $0.id == 42 } : []
        let tasks = chained ? script.tasks.filter { $0.sprite || $0.id != 42 } : script.tasks
        var result = HGSSMoveTaskVisuals.frame(tasks: tasks, at: frame, reducedMotion: reducedMotion,
            attackerIsPlayer: actorIsPlayer, targetIsActor: targetIsActor, spriteSequenceDuration: { task, sequence in
                spriteCatalog?.resource(for: task.spriteResources)?.duration(sequence: sequence)
            }, actorPoint: actorPicturePoint, targetPoint: targetPicturePoint, actorFootDistanceDS: actorFootDistanceDS,
                targetFootDistanceDS: targetFootDistanceDS, movePower: movePower, actorShadowHeightDS: actorShadowHeightDS, targetShadowHeightDS: targetShadowHeightDS,
                actorStartsHidden: actorStartsHidden)

        let affectsTarget = sourceScriptID == 378
        let shadowHeight = affectsTarget ? targetShadowHeightDS : actorShadowHeightDS
        if let pose = HGSSMoveAffineTasks.chainedPose(tasks: affine, at: frame, shadowHeight: shadowHeight ?? 0) {
            if affectsTarget {
                result.targetScale = pose.scale
                result.targetOffset.y += pose.yOffset * 2
                result.targetAnchorsFeet = false
            } else {
                result.actorScale = pose.scale
                result.actorOffset.y += pose.yOffset * 2
                result.actorAnchorsFeet = false
            }
        }
        return result
    }

    func samples(at frame: Int) -> [HGSSParticleSimulation.Sample] {
        guard motion.frames.indices.contains(frame) else { return [] }
        return motion.frames[frame]
    }

    /// The task callback deletes its emitter before the SPL draw that presents `frame`,
    /// so the one-tick-late buffer never shows that emitter's last simulated state.
    func presentedSamples(at frame: Int) -> [HGSSParticleSimulation.Sample] {
        let deletions = motion.taskDeletionFrames
        guard !deletions.isEmpty else { return samples(at: frame) }
        return samples(at: frame).filter { deletions[$0.instanceIndex] != frame + 1 }
    }

    func projection(for sample: HGSSParticleSimulation.Sample, at frame: Int) -> HGSSParticleProjection {
        let event = script.emitters[sample.instanceIndex]
        let camera = cameraTracks["\(sample.managerSlot):\(sample.managerGeneration)"]?.last { $0.frame <= frame }?.camera
        return HGSSParticleProjection(perspective: event.projectionType == 0, camera: camera)
    }
}
