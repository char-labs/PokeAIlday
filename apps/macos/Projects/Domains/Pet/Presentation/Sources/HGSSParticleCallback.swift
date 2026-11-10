import Foundation

/// Native single-battle initialization callback 17 (ov07_022215B4).
/// The callback runs once at emitter creation. Camera selectors are returned for the scene.
struct HGSSParticleCallback {
    typealias Motion = HGSSParticleSimulation
    typealias Vector = Motion.Vector

    struct Context {
        let actorWorld: Vector
        let targetWorld: Vector
        let actorIsPlayer: Bool
        var targetIsActor = false
        var actorVariants: [Int: Vector] = [:]
        var targetVariants: [Int: Vector] = [:]
    }
    struct Configuration {
        var state: Motion.EmitterState
        var diagnostics: [String]
        var cameraSelector: Int
        var cameraArguments: [Int]?
    }

    static func configure(emitter: HGSSOriginalMoveEffects.Emitter, blocks: [[Int]], context: Context,
                          state original: Motion.EmitterState) -> Configuration {
        var state = original
        var diagnostics: [String] = []
        var cursor = 0
        func read(_ count: Int) -> [Int]? {
            guard blocks.indices.contains(cursor), blocks[cursor].count == count else {
                diagnostics.append("Callback17 expected \(count) arguments at block \(cursor)"); return nil
            }
            defer { cursor += 1 }
            return blocks[cursor].map { Int(Int32(truncatingIfNeeded: $0)) }
        }
        guard let config = read(6) else { return .init(state: state, diagnostics: diagnostics, cameraSelector: 0) }
        let swapped = config[1] == 1 || config[1] == 3
        let firstIsPlayer = swapped ? !context.actorIsPlayer : context.actorIsPlayer
        let first = swapped ? context.targetWorld : context.actorWorld
        let second = swapped ? context.actorWorld : context.targetWorld
        let firstVariants = swapped ? context.targetVariants : context.actorVariants
        let secondVariants = swapped ? context.actorVariants : context.targetVariants
        let sign = firstIsPlayer ? 1 : -1
        let base = Vector(emitter.basePosition)
        func position(actor: Bool, variant: Int = 0) -> Vector {
            let variants = actor ? firstVariants : secondVariants
            if let value = variants[variant] { return value }
            if variant != 0 { diagnostics.append("Callback17 position variant \(variant) missing for \(actor ? "actor" : "target")") }
            return actor ? first : second
        }
        func mirrored(_ vector: Vector, absolute: Bool, includeZ: Bool = true) -> Vector {
            let factor = absolute ? 1.0 : Double(sign)
            return .init(x: vector.x * factor, y: vector.y * factor, z: vector.z * (includeZ ? factor : 1))
        }
        func directOffset() -> Vector {
            guard let arguments = read(4) else { return .init() }
            return mirrored(Vector(Array(arguments[1...3])), absolute: arguments[0] == 1)
        }
        var origin = Vector()
        let selector = config[2]
        switch selector {
        case 0: origin = state.position - base
        case 1, 34: origin = position(actor: true)
        case 2: origin = position(actor: false)
        case 3:
            if let arguments = read(4) {
                origin = mirrored(Vector(Array(arguments[1...3])), absolute: arguments[0] == 1, includeZ: false)
            }
        case 4, 12: origin = position(actor: true) + directOffset()
        case 5, 13: origin = position(actor: false) + directOffset()
        case 6, 7: origin = position(actor: selector == 6, variant: 1)
        case 8, 9: origin = position(actor: selector == 8, variant: 11)
        case 10, 11: origin = position(actor: selector == 10, variant: 2)
        case 14...27: origin = position(actor: selector % 2 == 0, variant: (selector - 14) / 2 + 3)
        case 28: origin = .init(x: 11488)
        case 30, 31, 32:
            origin = Vector(positionTables[selector]![firstIsPlayer ? 0 : 1])
        case 33: origin = .init(x: -5000, y: -6000)
        case 100, 101:
            let useActor = selector == 100
            let chosen = (useActor ? firstIsPlayer : !firstIsPlayer) ? 0 : 1
            var offset = Vector()
            for index in 0..<6 {
                if let arguments = read(4), index == chosen {
                    offset = mirrored(Vector(Array(arguments[1...3])), absolute: arguments[0] == 1)
                }
            }
            origin = position(actor: useActor) + offset
        default:
            diagnostics.append("Callback17 position selector \(selector) is not a single-battle selector")
            origin = state.position - base
        }
        state.position = base + origin
        switch config[3] {
        case 0: break
        case 1, 2:
            // 35CE0 is indexed by both roles. Its same-role entries are zero.
            state.axis = context.targetIsActor ? .init() : Vector(axisTables[1]![firstIsPlayer ? 0 : 1])
        case 4, 5: state.axis = Vector(axisTables[1]![firstIsPlayer ? 0 : 1])
        case 3: state.axis = .init(x: -800, y: 1200, z: 500)
        case 6, 7:
            let row = axisConstants
            let factor = firstIsPlayer || row[3] == 1 ? 1.0 : -1.0
            state.axis = Vector(Array(row[0...2])).multiplied(by: factor)
        case 8...21:
            state.axis = Vector(axisTables[config[3] / 2 * 2]![firstIsPlayer ? 0 : 1])
        case 22: state.axis = .init(x: -3410, y: -2644)
        case 24: state.axis = Vector(axisTables[24]![firstIsPlayer ? 0 : 1])
        case 25: state.axis = .init(x: -3440, y: 1952)
        case 26: state.axis = firstIsPlayer ? .init(x: 3776, y: 2112) : .init(x: -6000, y: -2200)
        default: diagnostics.append("Callback17 axis selector \(config[3]) is unsupported")
        }
        // Dispatch order follows ov07_022363D8 and consumes only implemented behavior blocks.
        for (mask, kind, scalarOffset) in [(2, 24, -1), (16, 26, -1), (32, 26, 4),
                                          (64, 27, 1), (128, 27, 2), (4096, 29, -1), (8192, 29, 4)] {
            guard config[4] & mask != 0 else { continue }
            guard let arguments = read(5) else { continue }
            guard var behavior = state.behaviorParameters[kind] ?? emitter.behaviors.first(where: { $0[0] == kind }) else {
                // The source setter silently ignores a behavior absent from the resource.
                continue
            }
            let command = arguments[0], absolute = arguments[1] == 1
            if scalarOffset >= 0 {
                var value = 0
                if command == 0 { value = behavior[scalarOffset] * (absolute ? 1 : sign) }
                if command == 1 { value = arguments[2] * (absolute ? 1 : sign) }
                behavior[scalarOffset] = kind == 27 ? Int(UInt16(truncatingIfNeeded: value)) : Int(Int16(truncatingIfNeeded: value))
            } else {
                var value = Vector()
                switch command {
                case 0: value = mirrored(Vector(Array(behavior[1...3])), absolute: absolute)
                case 1: value = mirrored(Vector(Array(arguments[2...4])), absolute: absolute)
                case 2 where kind != 24: value = first
                case 3 where kind != 24: value = second
                case 4 where kind == 29:
                    if arguments[3] != 0 {
                        value = .init(x: Double(Int(second.x) * arguments[2] / arguments[3]),
                                      y: Double(Int(second.y) * arguments[2] / arguments[3]),
                                      z: Double(Int(second.z) * arguments[2] / arguments[3]))
                    } else { diagnostics.append("Callback17 convergence ratio divides by zero") }
                default: break
                }
                // Gravity's direct mode returns before the relative-origin subtraction in217B4.
                if kind == 26 { value = .init(x: value.x - origin.x, y: value.y - origin.y, z: value.z) }
                else if kind != 24 || command != 1 { value = value - origin }
                for (offset, component) in [value.x, value.y, value.z].enumerated() {
                    behavior[offset + 1] = kind == 24 ? Int(Int16(truncatingIfNeeded: Int(component))) : Int(component)
                }
            }
            state.behaviorTargets.removeValue(forKey: kind)
            state.behaviorParameters[kind] = behavior
        }
        let cameraArguments = config[5] == 2 ? read(4) : nil
        if config[0] == 1 || config[0] == 2 {
            let secondIsPlayer = !firstIsPlayer
            state.position.z = base.z + Double(config[0] == 1 ? (secondIsPlayer ? 256 : -5120) : (secondIsPlayer ? 0 : -5376))
        } else if config[0] != 0 { diagnostics.append("Callback17 depth mode \(config[0]) is unsupported") }
        if cursor < blocks.count { diagnostics.append("Callback17 has \(blocks.count - cursor) unconsumed argument blocks") }
        return .init(state: state, diagnostics: diagnostics, cameraSelector: config[5], cameraArguments: cameraArguments)
    }

    // Numeric data copied from pinned overlay_07 source lookup tables, indexed by single-battle actor0/1.
    private static let axisConstants = [3176, 1960, -296, 0]
    private static let axisTables: [Int: [[Int]]] = [
        1: [[3776, 2112, 1532], [-4228, -2728, 1532]],
        8: [[2408, 1248, 0], [-1544, -936, 0]],
        10: [[1408, 1248, 0], [-1208, -936, 0]],
        12: [[2528, 1588, 0], [-4264, -5056, 0]],
        14: [[1952, 1096, 0], [-2016, -968, 0]],
        16: [[3200, 1720, 0], [-3520, -1976, 0]],
        18: [[1600, -64, 0], [-1856, -1608, 0]],
        20: [[3584, 2048, 0], [-3392, -1776, 0]],
        24: [[2864, 3752, 0], [-2944, 1456, 0]],
    ]
    private static let positionTables: [Int: [[Int]]] = [
        30: [[-11020, -3488, 0], [10880, 7656, 0]],
        31: [[-5760, -4352, 0], [9488, -1984, 0]],
        32: [[-4608, -4480, 0], [7624, 2248, 0]],
    ]
}
