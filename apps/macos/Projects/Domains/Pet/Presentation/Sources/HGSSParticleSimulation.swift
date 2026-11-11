import Foundation

/// SPL particle coordinates remain in original 20.12 fixed-point units until projection.
/// This is independent of combat RNG and does not interpret battle-script task callbacks.
struct HGSSParticleSimulation {
    /// FX_MUL is rounded; raw update shifts deliberately use Vector.multiplied instead.
    static func fixedMultiply(_ a: Double, _ b: Double) -> Double {
        Double((Int64(a) * Int64(b) + 2048) >> 12)
    }

    static func integerSquareRoot(_ value: UInt64) -> UInt64 {
        guard value > 0 else { return 0 }
        var root = UInt64(Double(value).squareRoot())
        while root > value / root { root -= 1 }
        while root + 1 <= value / (root + 1) { root += 1 }
        return root
    }

    /// Nitro's 4096-entry table indexes angles in steps of 16 and rounds signed 12-bit values.
    /// Generated values were compared against all 8192 sine/cosine entries of the pinned SDK table.
    private static let sineTable: [Double] = (0..<4096).map {
        (sin(Double($0) * 2 * .pi / 4096) * 4096).rounded()
    }
    static func sine(_ index: Int) -> Double { sineTable[(index & 65535) >> 4] }
    static func cosine(_ index: Int) -> Double { sine(index + 16384) }

    struct Vector: Equatable {
        var x = 0.0, y = 0.0, z = 0.0
        static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
        static func - (a: Self, b: Self) -> Self { .init(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
        func multiplied(by value: Double) -> Self { .init(x: floor(x * value), y: floor(y * value), z: floor(z * value)) }
        /// Nitro VEC_Normalize: integer division/square-root followed by the original rounded shift.
        var normalized: Self {
            let xi = Int64(x), yi = Int64(y), zi = Int64(z)
            let squared = xi * xi + yi * yi + zi * zi
            guard squared > 0 else { return .init() }
            let root = Int64(HGSSParticleSimulation.integerSquareRoot(UInt64(squared) << 2))
            let factor = ((Int64(1) << 56) / squared) * root
            func component(_ value: Int64) -> Double { Double((factor * value + (Int64(1) << 44)) >> 45) }
            return .init(x: component(xi), y: component(yi), z: component(zi))
        }
        func fxMultiplied(by value: Double) -> Self {
            .init(x: HGSSParticleSimulation.fixedMultiply(x, value), y: HGSSParticleSimulation.fixedMultiply(y, value), z: HGSSParticleSimulation.fixedMultiply(z, value))
        }
        func dot(_ other: Self) -> Double {
            Double((Int64(x) * Int64(other.x) + Int64(y) * Int64(other.y) + Int64(z) * Int64(other.z) + 2048) >> 12)
        }
        func cross(_ other: Self) -> Self {
            func component(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                Double((Int64(a) * Int64(b) - Int64(c) * Int64(d) + 2048) >> 12)
            }
            return .init(x: component(y, other.z, z, other.y), y: component(z, other.x, x, other.z), z: component(x, other.y, y, other.x))
        }
        init(x: Double = 0, y: Double = 0, z: Double = 0) { self.x = x; self.y = y; self.z = z }
        init(_ values: [Int]) {
            self.init(x: Double(values[0]), y: Double(values[1]), z: Double(values[2]))
        }
    }

    struct Random {
        var state: UInt32
        mutating func bits(_ count: Int) -> UInt32 {
            state = state &* 0x5eedf715 &+ 0x1b0cb173
            return state >> (32 - count)
        }
        mutating func range(_ value: Double) -> Double { floor(value * Double(Int(bits(9)) - 256) / 256) }
        mutating func scaled(_ value: Double, attenuation: Int, double: Bool = false) -> Double {
            let random = Int(bits(8))
            let multiplier = double ? 255 + attenuation - ((attenuation * random) >> 7) : 255 - ((attenuation * random) >> 8)
            return floor(value * Double(multiplier) / 256)
        }
        mutating func direction(planar: Bool = false) -> Vector {
            func component(_ bits: UInt32) -> Double { Double(Int32(bitPattern: bits << 8) >> 8) }
            let x = component(bits(24)), y = component(bits(24))
            let z = planar ? 0 : component(bits(24))
            return Vector(x: x, y: y, z: z).normalized
        }
    }

    struct Particle: Equatable {
        var position: Vector
        var velocity: Vector
        var age = 0
        var life: Int
        var scale: Double
        var rotation: Double
        var angularVelocity: Double
        var texture: Int
        var color: Int
        var alpha: Double
        var loopOffset = 0
        var isChild = false
        var animatedScale = 1.0
        var animatedAlpha = 1.0
        var emitterPosition = Vector()
        var polygonID = 0
        var opacity: Double { Double((Int(alpha * 31) * (Int(animatedAlpha * 31) + 1)) >> 5) / 31 }
    }
    struct EmitterInstance {
        var programIndex: Int = 0
        var managerSlot: Int = 0
        var managerGeneration: Int = 0
        /// Global particle-system index (first free of 16 at load); update and draw walk it ascending.
        var managerOrder: Int = 0
        var emitterIndex: Int
        var startFrame: Int = 0
        var positionMode: Int = 0
        var position = Vector()
        var axis: Vector? = nil
        var particleVelocity = Vector()
        var emitterVelocity = Vector()
        /// Absolute script frame at which further emissions cease; existing particles finish.
        var stopFrame: Int? = nil
        /// Command53 destroys the manager and its particles immediately, unlike an emission stop.
        var destroyFrame: Int? = nil
    }
    struct EmitterState {
        var position: Vector
        var axis: Vector
        var particleVelocity: Vector
        var emitterVelocity: Vector
        var radius: Double
        var length: Double
        var emissionCount: Double
        var scale: Double
        var particleLife: Int
        var terminated = false
        var deleteAtOldestParticleEnd = false
        var behaviorParameters: [Int: [Int]] = [:]
        var behaviorTargets: [Int: Vector] = [:]
    }
    struct Sample: Equatable {
        let emitter: Int
        let particle: Particle
        var programIndex: Int = 0
        var instanceIndex: Int = 0
        var managerSlot: Int = 0
        var managerGeneration: Int = 0
        var positionMode: Int = 0
        var emitterPosition: Vector { particle.emitterPosition }
    }
    struct Timeline {
        let frames: [[Sample]]
        let exhaustedPool: Bool
        var diagnostics: [String] = []
        var randomStates: [UInt32] = []
        var emitterEndFrames: [Int: Int] = [:]
        /// Emitters removed by a 65/66/72/73 task callback, keyed by instance index.
        var taskDeletionFrames: [Int: Int] = [:]
        var duration: Int { max(0, frames.count - 1) }
    }
    private struct Runtime {
        let instanceIndex: Int
        let instance: EmitterInstance
        let emitter: HGSSOriginalMoveEffects.Emitter
        var state: EmitterState
        var particles: [Particle] = []
        var children: [Particle] = []
        var fractional = 0
        var created = false
        var finished = false
        var discarded = false
    }

    private struct ManagerKey: Hashable {
        let slot: Int
        let generation: Int
    }
    private struct ResourceKey: Hashable {
        let managerSlot: Int
        let managerGeneration: Int
        let programIndex: Int
        let emitterIndex: Int
    }
    private struct BehaviorState {
        var parameters: [Int: [Int]]
        var targets: [Int: Vector]
    }
    private static func resourceKey(_ runtime: Runtime) -> ResourceKey {
        ResourceKey(managerSlot: runtime.instance.managerSlot, managerGeneration: runtime.instance.managerGeneration, programIndex: runtime.instance.programIndex, emitterIndex: runtime.instance.emitterIndex)
    }
    private static func synchronizeBehaviors(_ runtime: inout Runtime, shared: [ResourceKey: BehaviorState]) {
        if let behavior = shared[resourceKey(runtime)] {
            runtime.state.behaviorParameters = behavior.parameters
            runtime.state.behaviorTargets = behavior.targets
        }
    }
    private static func updateState(_ runtime: inout Runtime, frame: Int,
                                    shared: inout [ResourceKey: BehaviorState],
                                    update: ((Int, Int, inout EmitterState) -> Void)?) {
        synchronizeBehaviors(&runtime, shared: shared)
        update?(runtime.instanceIndex, frame, &runtime.state)
        shared[resourceKey(runtime)] = BehaviorState(parameters: runtime.state.behaviorParameters, targets: runtime.state.behaviorTargets)
    }

    /// SPLEmitter_ComputeOrthogonalAxes: the up vector (or X when the axis is vertical) crossed with the
    /// axis using one rounded FX_MUL per product; the second axis uses the first before either is normalised.
    static func orthogonalAxes(_ axis: Vector) -> (Vector, Vector) {
        func mul(_ a: Double, _ b: Double) -> Double { fixedMultiply(a, b) }
        var up = Vector(y: 4096)
        let dot = up.dot(axis)
        if dot == 4096 || dot == -4096 { up = Vector(x: 4096) }
        let first = Vector(x: mul(axis.y, up.z) - mul(axis.z, up.y), y: mul(axis.z, up.x) - mul(axis.x, up.z),
            z: mul(axis.x, up.y) - mul(axis.y, up.x))
        let second = Vector(x: mul(axis.y, first.z) - mul(axis.z, first.y), y: mul(axis.z, first.x) - mul(axis.x, first.z),
            z: mul(axis.x, first.y) - mul(axis.y, first.x))
        return (first.normalized, second.normalized)
    }

    static func initialPosition(_ emitter: HGSSOriginalMoveEffects.Emitter, index: Int, count: Int, random: inout Random, state: EmitterState? = nil, captureRadial: ((Vector) -> Void)? = nil) -> Vector {
        let type = emitter.flags & 15
        let radius = state?.radius ?? Double(emitter.radius), length = state?.length ?? Double(emitter.length)
        let axisKind = (emitter.flags >> 6) & 3
        let axis = [Vector(x: 0, y: 0, z: 4096), Vector(x: 0, y: 4096, z: 0), Vector(x: 4096), (state?.axis ?? Vector(emitter.axis)).normalized][axisKind]
        let (a, b) = orthogonalAxes(axis)
        // SPLUtil_TiltCoordinates tilts with the normalised cross product of the two axes, not the axis.
        let normal = a.cross(b).normalized
        func tilt(_ p: Vector) -> Vector {
            a.fxMultiplied(by: p.x) + b.fxMultiplied(by: p.y) + normal.fxMultiplied(by: p.z)
        }
        switch type {
        case 1: return random.direction().fxMultiplied(by: radius)
        case 2, 3, 5, 6, 7:
            var p: Vector
            if type == 3 {
                let angle = (index * 65536) / max(1, count)
                p = .init(x: sine(angle), y: cosine(angle))
            } else { p = random.direction(planar: true) }
            if type == 6 { captureRadial?(tilt(p)) }
            p = p.fxMultiplied(by: radius)
            if type == 5 || type == 7 {
                p.x = fixedMultiply(p.x, random.range(4096))
                p.y = fixedMultiply(p.y, random.range(4096))
            }
            if type == 6 || type == 7 { p.z = random.range(length) }
            return tilt(p)
        case 4, 8, 9:
            var p = random.direction()
            // The hemisphere side is tested against the unnormalised cross product of the two axes.
            let up = a.cross(b)
            if (type == 8 && p.dot(up) <= 0) || (type == 9 && p.dot(up) < 0) { p = p.multiplied(by: -1) }
            p = p.fxMultiplied(by: radius)
            if type == 4 {
                p.x = fixedMultiply(p.x, random.range(4096))
                p.y = fixedMultiply(p.y, random.range(4096))
                p.z = fixedMultiply(p.z, random.range(4096))
            } else if type == 9 {
                p.x = fixedMultiply(p.x, floor(random.range(4096) / 2) + 2048)
                p.y = fixedMultiply(p.y, floor(random.range(4096) / 2) + 2048)
                p.z = fixedMultiply(p.z, floor(random.range(4096) / 2) + 2048)
            }
            return p
        default: return .init()
        }
    }

    static func applyBehaviors(_ behaviors: [[Int]], to particle: inout Particle, base: Vector, random: inout Random) -> Vector {
        var acceleration = Vector()
        for behavior in behaviors {
            switch behavior[0] {
            case 24:
                acceleration = acceleration + Vector(Array(behavior[1...3]))
            case 25:
                if particle.age % max(1, behavior[4]) == 0 {
                    acceleration = acceleration + Vector(x: random.range(Double(behavior[1])), y: random.range(Double(behavior[2])), z: random.range(Double(behavior[3])))
                }
            case 26:
                let target = Vector(Array(behavior[1...3]))
                acceleration = acceleration + (target - particle.position - particle.velocity).multiplied(by: Double(behavior[4]) / 4096)
            case 27:
                let c = cosine(behavior[1]) / 4096, s = sine(behavior[1]) / 4096, p = particle.position
                switch behavior[2] {
                case 0: particle.position = .init(x: p.x, y: floor(p.y * c - p.z * s), z: floor(p.y * s + p.z * c))
                case 1: particle.position = .init(x: floor(p.x * c + p.z * s), y: p.y, z: floor(-p.x * s + p.z * c))
                default: particle.position = .init(x: floor(p.x * c - p.y * s), y: floor(p.x * s + p.y * c), z: p.z)
                }
            case 28:
                let plane = Double(behavior[1]), y = base.y + particle.position.y
                if (base.y < plane && y > plane) || (base.y >= plane && y < plane) {
                    particle.position.y = plane - base.y
                    if behavior[3] & 3 == 0 { particle.age = particle.life }
                    else { particle.velocity.y = -fixedMultiply(particle.velocity.y, Double(behavior[2])) }
                }
            case 29:
                particle.position = particle.position + (Vector(Array(behavior[1...3])) - particle.position).fxMultiplied(by: Double(behavior[4]))
            default: break
            }
        }
        return acceleration
    }

    static func simulate(_ program: HGSSOriginalMoveEffects.Program, seed: UInt32 = 1, particleLimit: Int = 200) -> Timeline {
        simulate(program, instances: program.emitters.indices.map { EmitterInstance(emitterIndex: $0) }, seed: seed, particleLimit: particleLimit)
    }

    static func simulate(_ program: HGSSOriginalMoveEffects.Program, instances: [EmitterInstance], seed: UInt32 = 1,
                         particleLimit: Int = 200,
                         update: ((Int, Int, inout EmitterState) -> Void)? = nil) -> Timeline {
        simulate(programs: [0: program], instances: instances, seed: seed, particleLimit: particleLimit, update: update)
    }

    /// The game's particle manager has 20 emitters and one shared pool of 200 particles.
    /// Caller-provided callbacks supply original task-controlled emitter transforms before each update.
    static func simulate(programs: [Int: HGSSOriginalMoveEffects.Program], instances: [EmitterInstance], seed: UInt32 = 1,
                         particleLimit: Int = 200,
                         update: ((Int, Int, inout EmitterState) -> Void)? = nil) -> Timeline {
        var diagnostics: [String] = []
        var runtimes: [Runtime] = []
        for (index, instance) in instances.enumerated() {
            guard let program = programs[instance.programIndex], program.emitters.indices.contains(instance.emitterIndex), instance.startFrame >= 0 else {
                diagnostics.append("Invalid emitter instance \(index)"); continue
            }
            let emitter = program.emitters[instance.emitterIndex]
            if let stop = instance.stopFrame, stop < instance.startFrame {
                diagnostics.append("Emitter stop precedes creation for instance \(index)"); continue
            }
            if let destroy = instance.destroyFrame, destroy < instance.startFrame {
                diagnostics.append("Emitter destruction precedes creation for instance \(index)"); continue
            }
            if emitter.life == 0, instance.stopFrame == nil, instance.destroyFrame == nil {
                diagnostics.append("Unbounded emitter instance \(index) requires a script stop frame")
            }
            let state = EmitterState(position: instance.position + Vector(emitter.basePosition), axis: instance.axis ?? Vector(emitter.axis),
                particleVelocity: instance.particleVelocity, emitterVelocity: instance.emitterVelocity,
                radius: Double(emitter.radius), length: Double(emitter.length), emissionCount: emitter.emissionCount,
                scale: emitter.scale, particleLife: emitter.particleLife)
            runtimes.append(Runtime(instanceIndex: index, instance: instance, emitter: emitter, state: state))
        }
        let duration = runtimes.map { runtime in
            let emitter = runtime.emitter
            let end = runtime.instance.stopFrame ?? (runtime.instance.startFrame + emitter.delay + max(1, emitter.life))
            let tail = end + emitter.particleLife + (emitter.child?[3] ?? 0) + 2
            return runtime.instance.destroyFrame.map { min(tail, $0) } ?? tail
        }.max() ?? 0
        var frames = Array(repeating: [Sample](), count: duration + 1)
        var randomStates: [UInt32] = []
        var random = Random(state: seed)
        var emitterEndFrames: [Int: Int] = [:]
        var taskDeletionFrames: [Int: Int] = [:]
        var exhausted = false
        var liveCounts: [ManagerKey: Int] = [:]
        var polygonIDs: [ManagerKey: Int] = [:]
        var saturatedSlots = Set<Int>()
        var sharedBehaviors: [ResourceKey: BehaviorState] = [:]
        // Newly-created emitters are inserted at the manager list's front.
        let order = runtimes.indices.sorted {
            let a = runtimes[$0], b = runtimes[$1]
            if a.instance.managerOrder != b.instance.managerOrder { return a.instance.managerOrder < b.instance.managerOrder }
            if a.instance.managerSlot != b.instance.managerSlot { return a.instance.managerSlot < b.instance.managerSlot }
            if a.instance.managerGeneration != b.instance.managerGeneration { return a.instance.managerGeneration < b.instance.managerGeneration }
            return a.instance.startFrame == b.instance.startFrame ? a.instanceIndex > b.instanceIndex : a.instance.startFrame > b.instance.startFrame
        }
        // SPLManager_New selects REVERSE: both update and draw walk the
        // PushFront emitter list from its newest entry (spl_manager.c302).
        let drawOrder = order
        for frame in 0...duration {
            // Manager teardown occurs in script order before this frame's replacement creation/update.
            for index in runtimes.indices {
                guard let destroy = runtimes[index].instance.destroyFrame, frame >= destroy, !runtimes[index].finished else { continue }
                let instance = runtimes[index].instance
                let manager = ManagerKey(slot: instance.managerSlot, generation: instance.managerGeneration)
                liveCounts[manager, default: 0] -= runtimes[index].particles.count + runtimes[index].children.count
                runtimes[index].particles = []
                runtimes[index].children = []
                runtimes[index].finished = true
                emitterEndFrames[runtimes[index].instanceIndex] = frame
            }
            for index in runtimes.indices where runtimes[index].instance.startFrame == frame && !runtimes[index].finished {
                let slot = runtimes[index].instance.managerSlot
                let generation = runtimes[index].instance.managerGeneration
                if runtimes.filter({ $0.instance.managerSlot == slot && $0.instance.managerGeneration == generation && $0.created && !$0.finished }).count == 20 {
                    runtimes[index].discarded = true
                    emitterEndFrames[runtimes[index].instanceIndex] = frame
                    diagnostics.append("Shared emitter pool exhausted (limit 20) in slot \(slot) for instance \(runtimes[index].instanceIndex)")
                } else {
                    runtimes[index].created = true
                    // Creation callbacks run in script order, before manager updates traverse newest-first.
                    updateState(&runtimes[index], frame: 0, shared: &sharedBehaviors, update: update)
                }
            }
            for runtimeIndex in order {
                var runtime = runtimes[runtimeIndex]
                let instance = runtime.instance, emitter = runtime.emitter
                guard runtime.created && !runtime.finished && !runtime.discarded else { continue }
                let localFrame = frame - instance.startFrame
                if localFrame > 0 { updateState(&runtime, frame: localFrame, shared: &sharedBehaviors, update: update) }
                else { synchronizeBehaviors(&runtime, shared: sharedBehaviors) }
                let slot = instance.managerSlot
                let manager = ManagerKey(slot: slot, generation: instance.managerGeneration)
                if let stop = instance.stopFrame, frame >= stop { runtime.state.terminated = true }
                //260DC/260F8 delete the whole emitter before this update when the oldest
                //parent reaches its lifetime, including any younger parents/children.
                if runtime.state.deleteAtOldestParticleEnd, let oldest = runtime.particles.last, oldest.age == oldest.life {
                    liveCounts[manager, default: 0] -= runtime.particles.count + runtime.children.count
                    runtime.particles = []; runtime.children = []; runtime.finished = true
                    runtimes[runtimeIndex] = runtime
                    emitterEndFrames[runtime.instanceIndex] = frame
                    taskDeletionFrames[runtime.instanceIndex] = frame
                    continue
                }
                let age = localFrame - emitter.delay
                if age >= 0, (emitter.life == 0 || age < emitter.life), !runtime.state.terminated,
                   age % max(1, emitter.interval) == 0 {
                    // Keep the original 12-bit fractional carry and do not truncate the requested count.
                    let total = Int(runtime.state.emissionCount * 4096) + runtime.fractional
                    let count = max(0, total >> 12)
                    runtime.fractional = total & 4095
                    for emissionIndex in 0..<count {
                        guard liveCounts[manager, default: 0] < max(0, particleLimit) else { exhausted = true; saturatedSlots.insert(slot); break }
                        let particle = emit(emitter, state: runtime.state, index: emissionIndex, count: count, random: &random)
                        runtime.particles.insert(particle, at: 0)
                        liveCounts[manager, default: 0] += 1
                    }
                }
                var parents: [Particle] = []
                for var particle in runtime.particles {
                    animate(emitter, particle: &particle, random: &random)
                    if emitter.flags & (1 << 15) != 0 { particle.emitterPosition = runtime.state.position }
                    advance(&particle, emitter: emitter, state: runtime.state, usesBehaviors: true, random: &random)
                    if let child = emitter.child {
                        let delay = particle.age * 4096 - ((particle.life * child[8] * 4096) >> 8)
                        if delay >= 0, (delay >> 12) % max(1, child[9]) == 0 {
                            for _ in 0..<child[7] {
                                guard liveCounts[manager, default: 0] < max(0, particleLimit) else { exhausted = true; saturatedSlots.insert(slot); break }
                                runtime.children.insert(emitChild(child, parent: particle, random: &random), at: 0)
                                liveCounts[manager, default: 0] += 1
                            }
                        }
                    }
                    // SPLManager's `current` is a 6-bit field compared against max 63, so it never exceeds
                    // max: after 63 it overflows to 0 and runs through all 64 IDs instead of returning to
                    // min 6. A particle that dies in this update still takes its ID first (reference trace).
                    if emitter.flags & (1 << 30) != 0 { particle.polygonID = 5 }
                    else {
                        particle.polygonID = polygonIDs[manager, default: 6]
                        polygonIDs[manager] = (particle.polygonID + 1) & 63
                    }
                    particle.age += 1
                    if particle.age <= particle.life { parents.append(particle) } else { liveCounts[manager, default: 0] -= 1 }
                }
                runtime.particles = parents
                var children: [Particle] = []
                for var particle in runtime.children {
                    if let child = emitter.child {
                        let rate = (particle.age << 8) / max(1, particle.life)
                        if child[0] & 2 != 0 {
                            let end = child[2]
                            particle.animatedScale = Double(end + ((end - 4096) * (rate - 255)) / 255) / 4096
                        }
                        if child[0] & 4 != 0 { particle.animatedAlpha = Double(((255 - rate) * 31) / 255) / 31 }
                        if child[0] & (1 << 5) != 0 { particle.emitterPosition = runtime.state.position }
                    }
                    advance(&particle, emitter: emitter, state: runtime.state, usesBehaviors: (emitter.child?[0] ?? 0) & 1 != 0, random: &random)
                    if emitter.flags & (1 << 31) != 0 { particle.polygonID = 5 }
                    else {
                        particle.polygonID = polygonIDs[manager, default: 6]
                        polygonIDs[manager] = (particle.polygonID + 1) & 63
                    }
                    particle.age += 1
                    if particle.age <= particle.life { children.append(particle) } else { liveCounts[manager, default: 0] -= 1 }
                }
                runtime.children = children
                let automatic = emitter.flags & (1 << 14) != 0 && emitter.life != 0 && age + 1 > emitter.life
                if (runtime.state.terminated || automatic), parents.isEmpty && children.isEmpty { runtime.finished = true }
                runtimes[runtimeIndex] = runtime
                if runtime.finished { emitterEndFrames[runtime.instanceIndex] = frame }
            }
            randomStates.append(random.state)
            // Default SPL reverse drawing order follows the newest-first emitter list.
            for runtimeIndex in drawOrder {
                let runtime = runtimes[runtimeIndex], emitter = runtime.emitter
                let parents = emitter.flags & (1 << 22) == 0 ? runtime.particles : []
                let ordered = emitter.flags & (1 << 21) != 0 ? runtime.children + parents : parents + runtime.children
                frames[frame] += ordered.map { Sample(emitter: runtime.instance.emitterIndex, particle: $0,
                    programIndex: runtime.instance.programIndex, instanceIndex: runtime.instanceIndex, managerSlot: runtime.instance.managerSlot, managerGeneration: runtime.instance.managerGeneration, positionMode: runtime.instance.positionMode) }
            }
        }
        for slot in saturatedSlots.sorted() { diagnostics.append("Shared particle pool exhausted (limit \(particleLimit)) in slot \(slot)") }
        if liveCounts.values.contains(where: { $0 > 0 }) { diagnostics.append("Particle lifetime exceeds simulated timeline; callback lifetime override needs a later script stop") }
        if emitterEndFrames.count == runtimes.count, let end = emitterEndFrames.values.max(), end < duration {
            frames = Array(frames.prefix(end + 1))
            randomStates = Array(randomStates.prefix(end + 1))
        }
        return Timeline(frames: frames, exhaustedPool: exhausted, diagnostics: diagnostics, randomStates: randomStates,
                        emitterEndFrames: emitterEndFrames, taskDeletionFrames: taskDeletionFrames)
    }

    private static func emit(_ emitter: HGSSOriginalMoveEffects.Emitter, state: EmitterState, index: Int, count: Int, random: inout Random) -> Particle {
        var cylinderRadial: Vector?
        let position = initialPosition(emitter, index: index, count: count, random: &random, state: state, captureRadial: { cylinderRadial = $0 })
        let magnitude = random.scaled(Double(emitter.velocityPosition), attenuation: emitter.attenuation[2], double: true)
        let axisMagnitude = random.scaled(Double(emitter.velocityAxis), attenuation: emitter.attenuation[2], double: true)
        // Cylinders use their radial direction even when their sampled position is zero.
        let direction = cylinderRadial?.normalized ?? (position == Vector() ? random.direction() : position.normalized)
        let velocity = direction.fxMultiplied(by: magnitude) + state.axis.fxMultiplied(by: axisMagnitude) + state.particleVelocity
        let scale = random.scaled(state.scale * 4096, attenuation: emitter.attenuation[0], double: true) / 4096
        var color = emitter.color
        if let curve = emitter.colorCurve, curve[5] & 1 != 0 {
            color = [curve[0], emitter.color, curve[1]][Int(random.bits(12)) % 3]
        }
        let rotation = emitter.flags & (1 << 13) != 0 ? Double(UInt16(truncatingIfNeeded: random.bits(32))) : Double(emitter.rotation[2])
        // The original casts the signed fixed-point product to u32 before shifting.
        let angularVelocity: Double
        if emitter.flags & (1 << 12) != 0 {
            let fixed = Int64(emitter.rotation[1] - emitter.rotation[0]) * Int64(random.bits(12)) + Int64(emitter.rotation[0]) * 4096
            angularVelocity = Double(Int16(truncatingIfNeeded: UInt32(truncatingIfNeeded: fixed) >> 12))
        } else { angularVelocity = 0 }
        let life = Int(random.scaled(Double(state.particleLife), attenuation: emitter.attenuation[1])) + 1
        var texture = emitter.texture
        if let textures = emitter.textureFrames, !textures.isEmpty {
            texture = emitter.textureFlags & 1 != 0 ? textures[Int(random.bits(12)) % textures.count] : textures[0]
        }
        let offset = emitter.flags & (1 << 20) != 0 ? Int(random.bits(8)) : 0
        return Particle(position: position, velocity: velocity, life: life, scale: scale,
            rotation: rotation, angularVelocity: angularVelocity, texture: texture, color: color,
            alpha: emitter.alpha, loopOffset: offset, emitterPosition: state.position)
    }

    private static func advance(_ particle: inout Particle, emitter: HGSSOriginalMoveEffects.Emitter, state: EmitterState, usesBehaviors: Bool, random: inout Random) {
        let behaviors = emitter.behaviors.map { original -> [Int] in
            var behavior = state.behaviorParameters[original[0]] ?? original
            if let target = state.behaviorTargets[original[0]], behavior.count >= 4 {
                behavior[1] = Int(target.x); behavior[2] = Int(target.y); behavior[3] = Int(target.z)
            }
            return behavior
        }
        let acceleration = usesBehaviors ? applyBehaviors(behaviors, to: &particle, base: particle.emitterPosition, random: &random) : Vector()
        particle.rotation = Double(UInt16(truncatingIfNeeded: Int(particle.rotation + particle.angularVelocity)))
        particle.velocity = particle.velocity.multiplied(by: Double(emitter.airResistance + 384) / 512) + acceleration
        particle.position = particle.position + particle.velocity + state.emitterVelocity
    }

    private static func emitChild(_ child: [Int], parent: Particle, random: inout Random) -> Particle {
        let velocity = parent.velocity.fxMultiplied(by: Double(child[4] * 16)) + Vector(x: random.range(Double(child[1])), y: random.range(Double(child[1])), z: random.range(Double(child[1])))
        let parentScale = (Int(parent.scale * 4096) * Int(parent.animatedScale * 4096)) >> 12
        let scale = Double((parentScale * (child[5] + 1)) >> 6) / 4096
        let rotationType = (child[0] >> 3) & 3
        let baseAlpha = (Int(parent.alpha * 31) * (Int(parent.animatedAlpha * 31) + 1)) >> 5
        return Particle(position: parent.position, velocity: velocity,
            life: max(1, child[3]), scale: scale,
            rotation: rotationType > 0 ? parent.rotation : 0,
            angularVelocity: rotationType == 2 ? parent.angularVelocity : 0,
            texture: child[10], color: child[0] & 64 != 0 ? child[6] : parent.color,
            alpha: Double(baseAlpha) / 31, isChild: true, emitterPosition: parent.emitterPosition)
    }

    static func animate(_ emitter: HGSSOriginalMoveEffects.Emitter, particle: inout Particle, random: inout Random) {
        let rate = ((65535 / max(1, particle.life)) * particle.age) >> 8
        let loop = (particle.loopOffset + (((65535 / max(1, emitter.loopFrames)) * particle.age) >> 8)) & 255
        if emitter.scaleCurve != nil {
            particle.animatedScale = animationCurve(emitter.scaleCurve,
                phase: Double(emitter.scaleFlags & 1 != 0 ? loop : rate) / 255, divisor: 4096)
        }
        if let curve = emitter.colorCurve, curve[5] & 1 == 0 {
            let age = curve[5] & 2 != 0 ? loop : rate
            let a: Int, b: Int, from: Int, to: Int
            if age < curve[2] { particle.color = curve[0] }
            else if age >= curve[4] { particle.color = curve[1] }
            else {
                if age < curve[3] { a = curve[0]; b = emitter.color; from = curve[2]; to = curve[3] }
                else { a = emitter.color; b = curve[1]; from = curve[3]; to = curve[4] }
                if curve[5] & 4 == 0 { particle.color = b }
                else {
                    particle.color = 0
                    for shift in [0, 5, 10] {
                        let start = (a >> shift) & 31, end = (b >> shift) & 31
                        particle.color |= (start + ((age - from) * (end - start)) / max(1, to - from)) << shift
                    }
                }
            }
        }
        if emitter.alphaCurve != nil {
            let value = animationCurve(emitter.alphaCurve,
                phase: Double(emitter.alphaFlags & 256 != 0 ? loop : rate) / 255, divisor: 1)
            particle.animatedAlpha = random.scaled(Double(Int(value)), attenuation: emitter.alphaFlags & 255) / 31
        }
        if let textures = emitter.textureFrames, !textures.isEmpty, emitter.textureFlags & 1 == 0 {
            let age = emitter.textureFlags & 2 != 0 ? loop : rate
            if let index = textures.indices.first(where: { age < emitter.textureStep! * ($0 + 1) }) {
                particle.texture = textures[index]
            }
        }
    }

    static func animationCurve(_ values: [Int]?, phase: Double, divisor: Double) -> Double {
        guard let values else { return 1 }
        let age = min(255, max(0, Int(phase * 255)))
        let a = values[0], b = values[1], c = values[2]
        if age < values[3] { return Double(a + age * (b - a) / values[3]) / divisor }
        if age < values[4] { return Double(b) / divisor }
        return Double(c + ((age - 255) * (c - b)) / max(1, 255 - values[4])) / divisor
    }
}
