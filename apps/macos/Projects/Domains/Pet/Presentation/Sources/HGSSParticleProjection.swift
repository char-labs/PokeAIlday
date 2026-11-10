import Foundation

/// Camera constants from pret/pokeheartgold e1d5a460, asm/unk_02014DA0.s
/// sub_02014DB4 and _020F6084/_020F6090. Coordinates are original 20.12 units.
/// The camera covers the whole 256×192 screen; the battle message clips its bottom 48px.
struct HGSSParticleProjection {
    typealias Vector = HGSSParticleSimulation.Vector

    var perspective = true
    var camera: HGSSParticleCamera.State? = nil
    private var usesPerspective: Bool { camera?.projectionType.map { $0 == 0 } ?? perspective }
    private var activeCamera: HGSSParticleCamera.State { camera ?? .neutral }
    private var focal: Double {
        let angle = activeCamera.perspectiveAngle
        let sin = HGSSParticleSimulation.sine(angle), cos = HGSSParticleSimulation.cosine(angle)
        return sin != 0 ? Self.viewport.height / 2 * cos / sin : .infinity
    }
    static let fixedOne = 4096.0
    static let cameraDistance = 4.0
    static let near = 1.0
    static let far = 900.0
    static let viewport = CGSize(width: 512, height: 384)
    static let center = CGPoint(x: 256, y: 192)
    // Camera half FOV0x2000=45 degrees: height/2 / tan(45°).
    static let focalLength = 192.0

    func pixelsPerWorldUnit(z: Double = 0) -> Double? {
        let state = activeCamera
        let view = camera == nil || state.hasNeutralPose ? Vector(z: z - 16384) : state.basis?.toView(Vector(z: z))
        guard let view else { return nil }
        let depth = -view.z / Self.fixedOne
        guard depth.isFinite, depth >= state.near / Self.fixedOne, depth <= state.far / Self.fixedOne else { return nil }
        return usesPerspective ? focal / depth : focal / (state.distance / Self.fixedOne)
    }

    func projectView(_ position: Vector) -> CGPoint? {
        let state = activeCamera
        let depth = -position.z / Self.fixedOne
        guard position.x.isFinite, position.y.isFinite, depth.isFinite,
              depth >= state.near / Self.fixedOne, depth <= state.far / Self.fixedOne,
              focal.isFinite, state.distance > 0 else { return nil }
        let scale = usesPerspective ? focal / depth : focal / (state.distance / Self.fixedOne)
        return CGPoint(x: Self.center.x + position.x / Self.fixedOne * scale,
                       y: Self.center.y - position.y / Self.fixedOne * scale)
    }

    func project(_ position: Vector) -> CGPoint? {
        if camera == nil || activeCamera.hasNeutralPose {
            return projectView(Vector(x: position.x, y: position.y, z: position.z - 16384))
        }
        guard let view = activeCamera.basis?.toView(position) else { return nil }
        return projectView(view)
    }

    /// Intersect the camera ray with a world-z plane. A camera parallel to that plane
    /// cannot provide a unique point; callers that need that distinction use this optional API.
    func unprojectOnPlane(screen: CGPoint, z: Double = 0) -> Vector? {
        let state = activeCamera
        guard focal.isFinite, focal != 0, let basis = state.basis else { return nil }
        let sx = (screen.x - Self.center.x) / focal
        let sy = (Self.center.y - screen.y) / focal
        let origin: Vector
        let direction: Vector
        if usesPerspective {
            origin = state.position
            direction = basis.directionToWorld(.init(x: sx * Self.fixedOne, y: sy * Self.fixedOne, z: -Self.fixedOne))
        } else {
            let scale = state.distance
            origin = state.position + basis.directionToWorld(.init(x: sx * scale, y: sy * scale))
            direction = basis.look.multiplied(by: -1)
        }
        guard abs(direction.z) > 0.000001 else { return nil }
        let t = (z - origin.z) / direction.z
        return .init(x: origin.x + direction.x * t, y: origin.y + direction.y * t, z: z)
    }

    /// The z argument is raw20.12, matching Vector and exported SPA coordinates.
    func unproject(screen: CGPoint, z: Double = 0) -> Vector {
        if camera == nil || activeCamera.hasNeutralPose {
            let depth = Self.cameraDistance - z / Self.fixedOne
            let scale = usesPerspective ? focal / depth : focal / Self.cameraDistance
            return Vector(x: (screen.x - Self.center.x) / scale * Self.fixedOne,
                          y: (Self.center.y - screen.y) / scale * Self.fixedOne, z: z)
        }
        return unprojectOnPlane(screen: screen, z: z) ?? activeCamera.target
    }

    /// SPLDraw_Billboard scales a [-1,+1] quad. Base scale and animation scale
    /// are world-unit factors; aspectRatio is the original fx16 (20.12) value.
    func billboardSize(baseScale: Double, aspectRatio: Int, animationScale: Double = 1,
                       scaleDirection: Int = 0, z: Double = 0) -> CGSize? {
        guard baseScale.isFinite, animationScale.isFinite,
              let pixels = pixelsPerWorldUnit(z: z) else { return nil }
        let xAnimation = scaleDirection == 0 || scaleDirection == 1 ? animationScale : 1
        let yAnimation = scaleDirection == 0 || scaleDirection != 1 ? animationScale : 1
        return CGSize(width: abs(baseScale * Double(aspectRatio) / Self.fixedOne * xAnimation * pixels * 2),
                      height: abs(baseScale * yAnimation * pixels * 2))
    }

    /// Absolute original battler anchors from31B90→31AD0→31A70/table3687C.
    /// The source selects role/projection/variant only: Pokepic heights, current
    /// picture coordinates and body task offsets never retarget these world positions.
    func variantPosition(role: Int, variant: Int) -> Vector? {
        guard Self.battlerVariants.indices.contains(role), (0..<12).contains(variant) else { return nil }
        let projection = usesPerspective ? 0 : 1
        return Vector(Self.battlerVariants[role][variant * 2 + projection])
    }

    // Source table:6roles ×12anchors ×2projection modes, raw20.12 coordinates.
    private static let battlerVariants: [[[Int]]] = [
        [
            [-9616, -5464, 64],
            [-10240, -6400, 64],
            [-3968, -3328, 64],
            [-6568, -4000, 64],
            [-3968, -3328, 64],
            [-6720, -5792, 64],
            [-8632, -6936, 0],
            [-8632, -6936, 0],
            [-12544, -3840, 0],
            [-12544, -3840, 0],
            [-9632, -5856, 0],
            [-9632, -5856, 0],
            [-4144, -5200, 0],
            [-4144, -5200, 0],
            [-12480, -4288, 0],
            [-12480, -4288, 0],
            [-1792, -4224, 0],
            [-1792, -4224, 0],
            [-8320, -4160, 0],
            [-8320, -4160, 0],
            [9080, 5536, 0],
            [9080, 5536, 0],
            [-6248, -2944, 0],
            [-6248, -2944, 0],
        ],
        [
            [11056, 4400, -5248],
            [10240, 3072, -5248],
            [9344, 2176, -5248],
            [8800, 6464, -5248],
            [9344, 2176, -5248],
            [14528, 8032, -5248],
            [12904, 5108, 0],
            [12904, 5108, 0],
            [5432, 6680, 0],
            [5432, 6680, 0],
            [13144, 11272, 0],
            [13144, 11272, 0],
            [16592, 5168, 0],
            [16592, 5168, 0],
            [13184, 7616, 0],
            [13184, 7616, 0],
            [16896, 3328, 0],
            [16896, 3328, 0],
            [10880, 4480, 0],
            [10880, 4480, 0],
            [-6936, -4832, 0],
            [-6936, -4832, 0],
            [8280, 5432, 0],
            [8280, 5432, 0],
        ],
        [
            [-14936, -5032, 64],
            [-15360, -6272, 64],
            [-9856, -3200, 64],
            [-11400, -2944, 64],
            [-9856, -3200, 64],
            [-9856, -3200, 64],
            [-9456, -3104, 0],
            [-9456, -3104, 0],
            [-17856, -3624, 0],
            [-17856, -3624, 0],
            [-12592, -2976, 0],
            [-12592, -2976, 0],
            [-6366, -3776, 0],
            [-6366, -3776, 0],
            [-14912, -2176, 0],
            [-14912, -2176, 0],
            [-6080, -5504, 0],
            [-6080, -5504, 0],
            [-12032, -3200, 0],
            [-12032, -3200, 0],
            [10824, 7488, 0],
            [10824, 7488, 0],
            [-9856, -3200, 0],
            [-9856, -3200, 0],
        ],
        [
            [7368, 5960, -5248],
            [13568, 2944, -5248],
            [13568, 2944, -5248],
            [12656, 5736, -5248],
            [13568, 2944, -5248],
            [13568, 2944, -5248],
            [17984, 6336, 0],
            [17984, 6336, 0],
            [8024, 6008, 0],
            [8024, 6008, 0],
            [13072, 6208, 0],
            [13072, 6208, 0],
            [17408, 5184, 0],
            [17408, 5184, 0],
            [16128, 7360, 0],
            [16128, 7360, 0],
            [20672, 3480, 0],
            [20672, 3480, 0],
            [13440, 5408, 0],
            [13440, 5408, 0],
            [-9536, -3120, 2728],
            [-9536, -3120, 2728],
            [13568, 2944, 0],
            [13568, 2944, 0],
        ],
        [
            [-5364, -6568, -1024],
            [-7552, -6912, -1024],
            [-2308, -5632, -1024],
            [-2984, -5272, -1024],
            [-2308, -5632, -1024],
            [-2308, -5632, -1024],
            [-2480, -5568, 0],
            [-2480, -5568, 0],
            [-8200, -4776, 0],
            [-8200, -4776, 0],
            [-5600, -6480, 0],
            [-5600, -6480, 0],
            [-632, -5176, 0],
            [-632, -5176, 0],
            [-8448, -8384, 0],
            [-8448, -8384, 0],
            [512, -6528, 0],
            [512, -6528, 0],
            [-6848, -6144, 0],
            [-6848, -6144, 0],
            [5152, 7488, 0],
            [5152, 7488, 0],
            [-2308, -5632, 0],
            [-2308, -5632, 0],
        ],
        [
            [15184, 4424, -7344],
            [6912, 4096, -7344],
            [6912, 4096, -7344],
            [6904, 8264, -7344],
            [6912, 4096, -7344],
            [6912, 4096, -7344],
            [12816, 5600, 0],
            [12816, 5600, 0],
            [2008, 4696, 0],
            [2008, 4696, 0],
            [8024, 6312, 0],
            [8024, 6312, 0],
            [11784, 6152, 0],
            [11784, 6152, 0],
            [9984, 9472, 0],
            [9984, 9472, 0],
            [13888, 3480, 0],
            [13888, 3480, 0],
            [6208, 5440, 0],
            [6208, 5440, 0],
            [-5408, -6000, 0],
            [-5408, -6000, 0],
            [6912, 4096, 0],
            [6912, 4096, 0],
        ],
    ]

    struct Placement: Equatable {
        var origin: Vector
        var axis: Vector?
        var behaviorKind: Int?
        var behaviorTarget: Vector?
        var cameraUpIsInverted: Bool?
        var diagnostics: [String] = []
    }

    /// Single-battle forms of overlay07's emitter initialisers. Blocks contain
    /// inline opcode55 payloads only (without marker/count words). Mode17's
    /// dynamic callback is handled by the timeline, not approximated here.
    func initialPlacement(mode: Int, actor: Vector, target: Vector,
                                 actorIsPlayer: Bool, basePosition: Vector,
                                 blocks: [[Int]] = [], existingConvergence: Vector? = nil,
                                 existingMagnet: Vector? = nil) -> Placement? {
        let player = actorIsPlayer ? actor : target
        switch mode {
        case 0, 18, 22: return Placement(origin: basePosition)
        case 1: return Placement(origin: player + basePosition)
        case 2: return Placement(origin: target + basePosition, cameraUpIsInverted: actorIsPlayer)
        case 3, 19, 21: return Placement(origin: actor + basePosition)
        case 4, 20: return Placement(origin: target + basePosition)
        case 5...16:
            guard blocks.count >= 8, blocks.prefix(8).allSatisfy({ $0.count == 3 }) else { return nil }
            let source = mode == 6 ? target : actor
            let destination = mode == 6 ? actor : target
            let sourceIsPlayer = mode == 6 ? !actorIsPlayer : actorIsPlayer
            var mirror = sourceIsPlayer ? 1.0 : -1.0
            // For single-battle roles0/1 the first of seven axis vectors is
            // selected, with its sign reversed for role1 (ov07_0222050C).
            let axis = Vector(blocks[0]).multiplied(by: mirror)
            let override = Vector(blocks[7])
            let anchor: Vector
            if override == Vector() { anchor = source }
            else {
                if override.x == 0 && override.y == 3200 { mirror = 1 }
                // The original callback uses the source anchor's z here.
                anchor = Vector(x: override.x * mirror, y: override.y * mirror, z: source.z * mirror)
            }
            var placement = Placement(origin: anchor + basePosition, axis: axis)
            guard mode >= 7 else { return placement }
            let convergence = mode <= 11
            let selector = convergence ? mode - 6 : mode - 11
            let goal: Vector
            switch selector {
            case 1:
                goal = ((convergence ? existingConvergence : existingMagnet) ?? Vector()).multiplied(by: mirror)
            case 2: goal = Vector(y: 3200 * mirror)
            case 3: goal = destination
            case 4: goal = source
            default:
                guard blocks.count >= 9, blocks[8].count == 4 else { return nil }
                var value = Vector(Array(blocks[8].prefix(3)))
                let mask = blocks[8][3]
                if [1, 4, 5, 7].contains(mask) { value.x *= mirror }
                if [2, 4, 6, 7].contains(mask) { value.y *= mirror }
                if [3, 5, 6, 7].contains(mask) { value.z *= mirror }
                goal = value
            }
            placement.behaviorKind = convergence ? 29 : 26
            // ov07_0222036C/0222043C subtract the requested absolute goal
            // from the emitter anchor, before adding the resource base offset.
            placement.behaviorTarget = anchor - goal
            return placement
        default: return nil
        }
    }

    /// Original SPL draw-type dispatch. Velocity, position and localPosition use20.12;
    /// baseScale/animationScale are factors, dbbScale/aspectRatio are rawfx16.
    /// Types0/1 are camera-facing billboards; type2 is a rotated3D polygon;
    /// type3 aligns that polygon to velocity (or towards the emitter).
    func quad(position: Vector, velocity: Vector = .init(), baseScale: Double,
              aspectRatio: Int, animationScale: Double = 1, scaleDirection: Int = 0,
              rotation: Double = 0, drawType: Int = 0, dbbScale: Int = 0,
              polygonRotationAxis: Int = 0, referencePlane: Int = 0,
              polygonOffset: [Int] = [0, 0], faceEmitter: Bool = false,
              localPosition: Vector? = nil, useViewSpace: Bool = false,
              emitterBasePosition: Vector = .init(), isChild: Bool = false) -> [CGPoint]? {
        guard let vertices = viewQuad(position: position, velocity: velocity, baseScale: baseScale,
            aspectRatio: aspectRatio, animationScale: animationScale, scaleDirection: scaleDirection,
            rotation: rotation, drawType: drawType, dbbScale: dbbScale,
            polygonRotationAxis: polygonRotationAxis, referencePlane: referencePlane,
            polygonOffset: polygonOffset, faceEmitter: faceEmitter, localPosition: localPosition,
            useViewSpace: useViewSpace, emitterBasePosition: emitterBasePosition, isChild: isChild) else { return nil }
        let projected = vertices.compactMap { projectView($0) }
        return projected.count == vertices.count ? projected : nil
    }

    var clipDepths: ClosedRange<Double> { activeCamera.near...activeCamera.far }
    /// X and Y coefficients of the 20.12 projection matrix Camera_ApplyPerspectiveType loads:
    /// MTX_Perspective(sin, cos, FX32_CONST(4 / 3), ...) or MTX_Ortho(±tan × distance, ...).
    var fixedProjectionScale: (x: Int64, y: Int64) {
        let state = activeCamera
        let sin = Int64(HGSSParticleSimulation.sine(state.perspectiveAngle))
        let cos = Int64(HGSSParticleSimulation.cosine(state.perspectiveAngle))
        // FX_Div: the hardware divider's truncated 64/32 quotient, rounded to 20.12.
        func divide(_ numerator: Int64, _ denominator: Int64) -> Int64 {
            denominator == 0 ? 0 : (((numerator << 32) / denominator) + 0x80000) >> 20
        }
        func multiply(_ a: Int64, _ b: Int64) -> Int64 { (a * b + 0x800) >> 12 }
        let aspect: Int64 = 5461
        if usesPerspective {
            let oneTan = divide(cos, sin)
            return (divide(oneTan, aspect), oneTan)
        }
        let y = multiply(divide(sin, cos), Int64(state.distance)), x = multiply(y, aspect)
        guard x != 0, y != 0 else { return (0, 0) }
        // FX_Mul32x64c(FX32_ONE * 2, FX_InvFx64c(r - l)).
        func inverseSpan(_ span: Int64) -> Int64 { (((Int64(4096) << 32) / span) * 8192 + 0x8000_0000) >> 32 }
        return (inverseSpan(2 * x), inverseSpan(2 * y))
    }
    var isPerspective: Bool { usesPerspective }

    func viewQuad(position: Vector, velocity: Vector = .init(), baseScale: Double,
              aspectRatio: Int, animationScale: Double = 1, scaleDirection: Int = 0,
              rotation: Double = 0, drawType: Int = 0, dbbScale: Int = 0,
              polygonRotationAxis: Int = 0, referencePlane: Int = 0,
              polygonOffset: [Int] = [0, 0], faceEmitter: Bool = false,
              localPosition: Vector? = nil, useViewSpace: Bool = false,
              emitterBasePosition: Vector = .init(), isChild: Bool = false) -> [Vector]? {
        guard polygonOffset.count == 2,
              baseScale.isFinite, animationScale.isFinite, rotation.isFinite else { return nil }
        // SPL constructs its matrix in20.12, rounding each FX_MUL before
        // multiplying vertices. Keeping these as floating factors loses source
        // quantisation, particularly on animated directional beams.
        let multiply = HGSSParticleSimulation.fixedMultiply
        var rawScaleY = (baseScale * Self.fixedOne).rounded()
        var rawScaleX = multiply(rawScaleY, Double(aspectRatio))
        let rawAnimation = (animationScale * Self.fixedOne).rounded()
        if scaleDirection == 0 || scaleDirection == 1 { rawScaleX = multiply(rawScaleX, rawAnimation) }
        if scaleDirection == 0 || scaleDirection == 2 || (drawType == 0 && scaleDirection != 1) {
            rawScaleY = multiply(rawScaleY, rawAnimation)
        }
        let scaleX = rawScaleX / Self.fixedOne, scaleY = rawScaleY / Self.fixedOne
        // G3_Vtx10 keeps ten bits per coordinate, so the polygon offset moves in 1/64 unit steps.
        let dx = Double((polygonOffset[0] >> 6) << 6) / Self.fixedOne
        let dy = Double((polygonOffset[1] >> 6) << 6) / Self.fixedOne
        let corners = [(-1.0, 1.0), (1, 1), (1, -1), (-1, -1)]
        let c = HGSSParticleSimulation.cosine(Int(rotation)) / Self.fixedOne
        let s = HGSSParticleSimulation.sine(Int(rotation)) / Self.fixedOne
        var points: [Vector] = []
        for (x, y) in corners {
            let offset: Vector
            switch drawType {
            case 1:
                // SPLDraw_DirectionalBillboard: velocity × camera look vector,
                // then a depth-facing attenuation of its long axis.
                guard let basis = activeCamera.basis else { return nil }
                let direction = basis.directionToView(velocity.cross(basis.look).normalized)
                guard direction != Vector() else { return nil }
                let unitVelocity = velocity.normalized
                // The source adds three separately rounded products here,
                // rather than VEC_DotProduct's single rounded sum.
                let dot = abs(multiply(unitVelocity.x, -basis.look.x)
                    + multiply(unitVelocity.y, -basis.look.y) + multiply(unitVelocity.z, -basis.look.z))
                let length = multiply(rawScaleY, multiply(Self.fixedOne - dot, Double(dbbScale)) + Self.fixedOne)
                offset = Vector(x: multiply(direction.x, rawScaleX) * (x + dx)
                                    + multiply(-direction.y, length) * (y + dy),
                                y: multiply(direction.y, rawScaleX) * (x + dx)
                                    + multiply(direction.x, length) * (y + dy))
            case 2, 3, 4:
                // SPLDraw_Polygon and SPLDraw_DirectionalPolygon hand the geometry engine 20.12
                // matrices; every product below is the truncating (sum >> 12) of MTX_Concat43, of
                // the engine's matrix multiply and of its vertex transform.
                guard let basis = activeCamera.basis else { return nil }
                typealias Matrix = [[Int64]]
                func concat(_ a: Matrix, _ b: Matrix) -> Matrix {
                    a.map { row in (0..<3).map { column in (row[0] * b[0][column] + row[1] * b[1][column] + row[2] * b[2][column]) >> 12 } }
                }
                func row(_ vector: Vector) -> [Int64] { [Int64(vector.x), Int64(vector.y), Int64(vector.z)] }
                func fixed(_ a: Int64, _ b: Int64) -> Int64 { (a * b + 2048) >> 12 }
                let sine = Int64(HGSSParticleSimulation.sine(Int(rotation))), cosine = Int64(HGSSParticleSimulation.cosine(Int(rotation)))
                var rotationMatrix: Matrix
                if polygonRotationAxis == 0 {
                    rotationMatrix = [[cosine, 0, -sine], [0, 4096, 0], [sine, 0, cosine]]
                } else {
                    // SPLUtil_RotateXYZ: FX32_CONST(1 / 3) = 1365, FX32_SQRT1_3 = 2365.
                    let common = fixed(4096 - cosine, 1365), sinePart = fixed(sine, 2365)
                    let minus = common + sinePart, plus = common - sinePart, diagonal = common + cosine
                    rotationMatrix = [[diagonal, plus, minus], [minus, diagonal, plus], [plus, minus, diagonal]]
                }
                if drawType != 2 {
                    let unit: Vector
                    if faceEmitter { unit = (localPosition ?? position).normalized.multiplied(by: -1) }
                    else { unit = velocity.normalized }
                    guard unit != Vector() else { return nil }
                    // VEC_DotProduct with (0, 1, 0) compared against FX32_CONST(0.8) = 3277.
                    let axis = abs(unit.y) > 3277 ? Vector(x: Self.fixedOne) : Vector(y: Self.fixedOne)
                    // These cross products are deliberately not normalised in SPL.
                    let first = unit.cross(axis), second = unit.cross(first)
                    rotationMatrix = concat(rotationMatrix, [row(first), row(unit), row(second)])
                }
                let scales = [Int64(rawScaleX), Int64(rawScaleY), Int64(rawScaleY)]
                let load: Matrix = isChild
                    ? rotationMatrix.map { row in (0..<3).map { (row[$0] * scales[$0]) >> 12 } }
                    : (0..<3).map { index in rotationMatrix[index].map { (scales[index] * $0) >> 12 } }
                let viewMatrix: Matrix = [[Int64(basis.right.x), Int64(basis.up.x), Int64(basis.look.x)],
                    [Int64(basis.right.y), Int64(basis.up.y), Int64(basis.look.y)],
                    [Int64(basis.right.z), Int64(basis.up.z), Int64(basis.look.z)]]
                let model = concat(load, viewMatrix)
                let world = useViewSpace ? position - emitterBasePosition : position
                var translation = concat([row(world)], viewMatrix)[0]
                let viewTranslation = row(useViewSpace ? basis.translation + emitterBasePosition : basis.translation)
                for index in 0..<3 { translation[index] += viewTranslation[index] }
                // G3_Vtx10 keeps ten bits per coordinate: 1/64 unit steps.
                func vertexCoordinate(_ corner: Double, _ offset: Int) -> Int64 { ((Int64(corner) * 4096 + Int64(offset)) >> 6) << 6 }
                let vx = vertexCoordinate(x, polygonOffset[0]), vOther = vertexCoordinate(y, polygonOffset[1])
                let vy = referencePlane == 0 ? vOther : 0, vz = referencePlane == 0 ? 0 : vOther
                let transformed = (0..<3).map { ((vx * model[0][$0] + vy * model[1][$0] + vz * model[2][$0]) >> 12) + translation[$0] }
                points.append(Vector(x: Double(transformed[0]), y: Double(transformed[1]), z: Double(transformed[2])))
                continue
            default:
                offset = Vector(x: multiply(c * Self.fixedOne, rawScaleX) * (x + dx)
                                    + multiply(-s * Self.fixedOne, rawScaleY) * (y + dy),
                                y: multiply(s * Self.fixedOne, rawScaleX) * (x + dx)
                                    + multiply(c * Self.fixedOne, rawScaleY) * (y + dy))
            }
            guard let basis = activeCamera.basis else { return nil }
            let center = useViewSpace ? basis.toView(position - emitterBasePosition) + emitterBasePosition : basis.toView(position)
            // The engine's vertex transform truncates the summed products.
            let view = center + Vector(x: floor(offset.x), y: floor(offset.y), z: floor(offset.z))
            guard view.x.isFinite, view.y.isFinite, view.z.isFinite else { return nil }
            points.append(view)
        }
        return points
    }

    /// Quad corners for the original camera-facing billboard rotation. No path
    /// interpolation is introduced; vertices follow the source particle position.
    func billboardCorners(position: Vector, baseScale: Double, aspectRatio: Int,
                          animationScale: Double = 1, scaleDirection: Int = 0,
                          rotation: Double = 0, polygonOffset: [Int] = [0, 0]) -> [CGPoint]? {
        quad(position: position, baseScale: baseScale, aspectRatio: aspectRatio,
             animationScale: animationScale, scaleDirection: scaleDirection,
             rotation: rotation, drawType: 0, polygonOffset: polygonOffset)
    }
}
