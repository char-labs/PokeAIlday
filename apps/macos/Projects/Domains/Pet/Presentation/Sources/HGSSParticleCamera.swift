import Foundation

/// Particle camera from camera.c and overlay07's ov07_02236444 selector table.
/// Angles and coordinates retain Nitro's unsigned16 / signed20.12 representation.
struct HGSSParticleCamera {
    typealias Motion = HGSSParticleSimulation
    typealias Vector = Motion.Vector

    struct Basis: Equatable {
        let right: Vector
        let up: Vector
        let look: Vector
        let translation: Vector

        func directionToView(_ vector: Vector) -> Vector {
            func component(_ axis: Vector) -> Double {
                floor((vector.x * axis.x + vector.y * axis.y + vector.z * axis.z) / 4096)
            }
            return .init(x: component(right), y: component(up), z: component(look))
        }
        func toView(_ point: Vector) -> Vector { directionToView(point) + translation }
        func directionToWorld(_ vector: Vector) -> Vector {
            .init(x: (right.x * vector.x + up.x * vector.y + look.x * vector.z) / 4096,
                  y: (right.y * vector.x + up.y * vector.y + look.y * vector.z) / 4096,
                  z: (right.z * vector.x + up.z * vector.y + look.z * vector.z) / 4096)
        }
    }

    struct State: Equatable {
        var position = Vector(z: 16384)
        var target = Vector()
        var up = Vector(y: 4096)
        var distance = 16384.0
        var angles = [0, 0, 0]
        var perspectiveAngle = 8192
        var projectionType: Int? = nil
        var near = 4096.0
        var far = 3686400.0
        static let neutral = Self()

        var hasNeutralPose: Bool {
            position == .init(z: 16384) && target == .init() && up == .init(y: 4096)
                && distance == 16384 && perspectiveAngle == 8192 && near == 4096 && far == 3686400
        }

        /// MTX_LookAt's fixed-point matrix: normalise look/right, cross look/right for up,
        /// and use rounded dot products for its translation column.
        var basis: Basis? {
            let look = (position - target).normalized
            guard look != Vector() else { return nil }
            let right = up.cross(look).normalized
            guard right != Vector() else { return nil }
            let vertical = look.cross(right)
            return Basis(right: right, up: vertical, look: look,
                translation: .init(x: -position.dot(right), y: -position.dot(vertical), z: -position.dot(look)))
        }

        mutating func setAngles(_ values: [Int]) {
            angles = values.prefix(3).map { Int(UInt16(truncatingIfNeeded: $0)) }
            let sinY = Motion.sine(angles[1]), cosX = Motion.cosine(angles[0])
            let cosY = Motion.cosine(angles[1]), sinNegativeX = Motion.sine(-angles[0])
            // Camera_CalcLookAtPosFromTargetAndAngle does not use angle.z as camera roll.
            position = target + Vector(x: Motion.fixedMultiply(Motion.fixedMultiply(sinY, distance), cosX),
                y: Motion.fixedMultiply(sinNegativeX, distance),
                z: Motion.fixedMultiply(Motion.fixedMultiply(cosY, distance), cosX))
        }
    }

    struct Configuration {
        var state: State
        var diagnostics: [String] = []
    }

    static func configuration(selector: Int, arguments: [Int]? = nil, actorIsPlayer: Bool,
                              actorWorld: Vector = .init(), targetWorld: Vector = .init(),
                              actorLookAt: Vector? = nil, targetLookAt: Vector? = nil,
                              previous: State = .neutral) -> Configuration {
        var state = previous
        var notes: [String] = []
        switch selector {
        case 0: state.setAngles([0, 0, 0])
        case 1:
            state.projectionType = 1
            state.setAngles([0x2000, 0x2000, 0])
        case 2:
            guard let arguments, arguments.count == 4 else {
                return .init(state: state, diagnostics: ["Camera selector2 requires four inline arguments"])
            }
            state.setAngles(Array(arguments[1...3]))
        case 3:
            state.projectionType = 1
            state.setAngles([0xd000, 0x2000, 0x1000])
        case 4:
            state.projectionType = 1
            state.setAngles([0x2420, 0x0ea0, 0])
        case 5:
            state.projectionType = 1
            state.setAngles([0xc200, 0x1740, 0x1000])
        case 6:
            state.projectionType = 1
            state.setAngles([0, 0, 0xe890])
        case 7:
            state.target = actorLookAt ?? actorWorld
            if actorLookAt == nil { notes.append("Camera actor target variant10 was not provided") }
        case 8:
            state.target = targetLookAt ?? targetWorld
            if targetLookAt == nil { notes.append("Camera target variant10 was not provided") }
        default: notes.append("Unsupported particle camera selector \(selector)")
        }
        if state.basis == nil { notes.append("Degenerate particle camera look-at basis") }
        return .init(state: state, diagnostics: notes)
    }

    /// Emitter callback1 recomputes its existing angle; callback2 chooses the defender's
    /// normal/inverted up vector (ov07_02220030 and ov07_02231DE8).
    static func initializer(mode: Int, actorIsPlayer: Bool, previous: State = .neutral) -> Configuration {
        var state = previous
        if mode == 1 { state.setAngles(state.angles) }
        if mode == 2 { state.up = .init(y: actorIsPlayer ? -4096 : 4096) }
        return .init(state: state)
    }
}
