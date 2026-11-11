import AppKit

/// Reference particle-plane renderer. Battle ov12_02239810 requests manual
/// submission order and Z buffering. SPL's default attributes disable translucent
/// depth writes; opaque texels still write depth. Color is RGB6/alpha5 throughout.
@MainActor
struct HGSSParticleCompositor {
    struct PokepicCommand {
        let image: NSImage
        /// TL,TR,BR,BL in the512×384 canvas, including source rotation/scale.
        let corners: [CGPoint]
        let z: Int
        let polygonID: Int
        var alpha: Int = 31
        /// Texel origin of this picture in the source 240×240 atlas (sPokepicUVParams). The reference
        /// core accumulates texture coordinates in single precision from this origin.
        var atlasOrigin: (u: Int, v: Int) = (0, 0)
    }

    /// NNS_G2dSetupSoftwareSpriteCamera: ortho[-1024,+1024],scaleW1024.
    /// clipZ=-z*4096,clipW=1024*4096; retain the DS viewport's integer conversion.
    static func pokepicDepth(z: Int) -> Int32 {
        Int32(min(0xFFFFFF, max(0, ((-Int64(z) * 16) + 0x3FFF) * 0x200)))
    }

    struct Pixel: Equatable {
        var color: UInt32 = 0
        var depth: Int32 = 0xFFFFFF
        var opaqueID = 0
        var translucentID = -1
        var backFacing = false
        var lastWasTranslucent = false

        @discardableResult mutating func plot(color source: UInt32, depth z: Int32, polygonID: Int,
                                             frontFacing: Bool = true, translucentDepthWrite: Bool = false) -> Bool {
            let alpha = Int(source >> 24)
            guard alpha > 0 else { return false }
            let equalFrontOverBack = frontFacing && backFacing && !lastWasTranslucent
            guard z < depth || (equalFrontOverBack && z == depth) else { return false }
            if alpha == 31 {
                color = source
                depth = z
                opaqueID = polygonID
                // An opaque write keeps the last translucent polygon ID, so a later translucent
                // fragment with that ID is still rejected (DeSmuME rasterizer; move 217 tick 36).
                lastWasTranslucent = false
            } else {
                guard translucentID != polygonID else { return false }
                let destinationAlpha = Int(color >> 24)
                if destinationAlpha == 0 { color = source }
                else {
                    let weight = alpha + 1
                    var result = UInt32(max(alpha, destinationAlpha)) << 24
                    for shift in [0, 8, 16] {
                        let src = Int((source >> shift) & 63), dst = Int((color >> shift) & 63)
                        result |= UInt32((src * weight + dst * (32 - weight)) >> 5) << shift
                    }
                    color = result
                }
                if translucentDepthWrite { depth = z }
                translucentID = polygonID
                lastWasTranslucent = true
            }
            backFacing = !frontFacing
            return true
        }
    }

    /// The SDK's MTX_PerspectiveW/OrthoW coefficients and DS viewport Z
    /// conversion retain their integer rounding before screen-linear interpolation.
    struct DepthTransform {
        let zz: Int64
        let zw: Int64
        let perspective: Bool
        init(near: Double, far: Double, perspective: Bool) {
            self.perspective = perspective
            let n = Int64(near), f = Int64(far)
            let inverse = (Int64(1) << 44) / (n - f)
            func multiply(_ value: Int64) -> Int64 { (value * inverse + (Int64(1) << 31)) >> 32 }
            if perspective {
                zz = multiply(f + n)
                zw = multiply((2 * n * f + 2048) >> 12)
            } else {
                zz = multiply(8192)
                zw = multiply(f + n)
            }
        }
        func project(_ viewZ: Double) -> Int32 {
            let z = Int64(viewZ)
            let clipZ = ((z * zz) >> 12) + zw
            let w = perspective ? -z : 4096
            guard w != 0 else { return 0x7FFE00 }
            let value = ((clipZ * 0x4000 / w) + 0x3FFF) * 0x200
            return Int32(min(0xFFFFFF, max(0, value)))
        }
    }

    private final class Texture: NSObject {
        let width: Int, height: Int
        let pixels: [UInt32]
        init?(_ image: NSImage, paletteAlpha: Int? = nil) {
            let bitmap: NSBitmapImageRep
            if let direct = image.representations.first as? NSBitmapImageRep { bitmap = direct }
            else if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { bitmap = NSBitmapImageRep(cgImage: cg) }
            else { return nil }
            width = bitmap.pixelsWide; height = bitmap.pixelsHigh
            var result = [UInt32](); result.reserveCapacity(width * height)
            var rgba = [Int](repeating: 0, count: 4)
            for y in 0..<height { for x in 0..<width {
                bitmap.getPixel(&rgba, atX: x, y: y)
                func channel(_ c: Int) -> UInt32 {
                    if paletteAlpha != nil {
                        let value5 = (rgba[c] * 31 + 127) / 255
                        return UInt32(value5 == 0 ? 0 : (value5 << 1) + 1)
                    }
                    return UInt32((rgba[c] * 63 + 127) / 255)
                }
                var alpha = (rgba[3] * 31 + 127) / 255
                if let paletteAlpha { alpha = ((alpha + 1) * (min(31, max(0, paletteAlpha)) + 1) - 1) >> 5 }
                result.append(channel(0) | (channel(1) << 8) | (channel(2) << 16) | (UInt32(alpha) << 24))
            } }
            pixels = result
        }
    }
    private static let textures: NSCache<NSImage, Texture> = {
        let cache = NSCache<NSImage, Texture>(); cache.countLimit = 512; cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    private final class PokepicTextures: NSObject {
        var alphas: [Int: Texture] = [:]
    }
    private static let pokepicTextures: NSCache<NSImage, PokepicTextures> = {
        let cache = NSCache<NSImage, PokepicTextures>(); cache.countLimit = 128; cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    private struct Vertex {
        var x: Double, y: Double, z: Double
        var reciprocal: Double, u: Double, v: Double
    }

    static func prewarm(samples: [HGSSParticleSimulation.Sample], programs: [Int: HGSSOriginalMoveEffects.Program],
                        projection: (HGSSParticleSimulation.Sample) -> HGSSParticleProjection,
                        pokepics: [PokepicCommand] = [], bundle: Bundle) {
        _ = render(samples: samples, programs: programs, projection: projection, pokepics: pokepics, bundle: bundle)
    }

    static func render(samples: [HGSSParticleSimulation.Sample], programs: [Int: HGSSOriginalMoveEffects.Program],
                       projection: (HGSSParticleSimulation.Sample) -> HGSSParticleProjection,
                       pokepics: [PokepicCommand] = [], unblended: Bool = false, unblendedMask: [Bool]? = nil, underlay: [UInt8]? = nil, brightness: Int = 0, bundle: Bundle) -> NSImage? {
        guard !samples.isEmpty || !pokepics.isEmpty else { return nil }
        var buffer = [Pixel](repeating: Pixel(), count: 256 * 192)
        struct Polygon {
            let vertices: [Vertex]
            let texture: Texture
            let polygonID: Int
            let translucent: Bool
            var atlasOrigin: (u: Int, v: Int) = (0, 0)
            var points: [ReferenceEdge.Point]? = nil
        }
        var polygons: [Polygon] = []
        for sample in samples {
            guard let program = programs[sample.programIndex], program.emitters.indices.contains(sample.emitter) else { continue }
            let camera = projection(sample)
            guard let prepared = HGSSParticlePainter.prepare(sample, program: program, emitter: program.emitters[sample.emitter],
                projection: camera, mirror: false, bundle: bundle) else { continue }
            let texture: Texture
            if let cached = textures.object(forKey: prepared.image) { texture = cached }
            else {
                guard let decoded = Texture(prepared.image) else { continue }
                texture = decoded
                textures.setObject(decoded, forKey: prepared.image, cost: decoded.pixels.count * 4)
            }
            guard prepared.vertices.count == 4 else { continue }
            let depth = DepthTransform(near: camera.clipDepths.lowerBound, far: camera.clipDepths.upperBound,
                perspective: camera.isPerspective)
            let points = referencePoints(view: prepared.vertices, scale: camera.fixedProjectionScale, depth: depth,
                textureWidth: texture.width, textureHeight: texture.height)
            guard points.count >= 3 else { continue }
            // A3I5/A5I3 classify the entire polygon as translucent, including
            // texels whose sampled alpha is31 (DS geometry engine texfmt1/6).
            let format = program.textureParameters.flatMap { $0.indices.contains(sample.particle.texture) ? $0[sample.particle.texture] : nil } ?? 1
            polygons.append(Polygon(vertices: [], texture: texture, polygonID: sample.particle.polygonID,
                translucent: format & 15 == 1 || format & 15 == 6 || sample.particle.alpha < 1 || sample.particle.animatedAlpha < 1,
                points: points))
        }
        // The battle renderer submits PokepicManager_DrawAll after all SPL managers.
        for command in pokepics {
            guard command.corners.count == 4, command.alpha > 0 else { continue }
            let entries = pokepicTextures.object(forKey: command.image) ?? PokepicTextures()
            let texture: Texture
            if let cached = entries.alphas[command.alpha] { texture = cached }
            else {
                guard let decoded = Texture(command.image, paletteAlpha: command.alpha) else { continue }
                texture = decoded
                entries.alphas[command.alpha] = decoded
                pokepicTextures.setObject(entries, forKey: command.image,
                    cost: entries.alphas.values.reduce(0) { $0 + $1.pixels.count * 4 })
            }
            let z = Double(pokepicDepth(z: command.z))
            let uv = [CGPoint.zero, .init(x: 1, y: 0), .init(x: 1, y: 1), .init(x: 0, y: 1)]
            let vertices = zip(command.corners, uv).map {
                Vertex(x: $0.x / 2, y: $0.y / 2, z: z, reciprocal: 1, u: $1.x, v: $1.y)
            }
            // Every picture goes through the geometry engine: the inexact OrthoW Y scale (-43691) and the
            // 1/16-pixel viewport truncation move single texel picks even when it stays on screen (move 165
            // ticks 22–23), and one that leaves the viewport is also clipped in clip space.
            let points: [ReferenceEdge.Point]? = pokepicReferencePoints(vertices, clipZ: Float(-command.z), texture: texture,
                atlasOrigin: command.atlasOrigin)
            polygons.append(Polygon(vertices: vertices, texture: texture, polygonID: command.polygonID,
                translucent: command.alpha < 31, atlasOrigin: command.atlasOrigin, points: points))
        }
        // Manual sorting preserves translucent submission order, but the DS
        // ALWAYS renders opaque polygons first (geometry-engine FLUSH bit0).
        // Painting SPL before later opaque pictures incorrectly erased hit FX
        // because normal translucent polygons do not write the depth buffer.
        let opaque = polygons.enumerated().filter { !$0.element.translucent }.sorted { lhs, rhs in
            func ys(_ polygon: Polygon) -> [Double] { polygon.points?.map { Double($0.y) / 16 } ?? polygon.vertices.map(\.y) }
            let lbottom = ys(lhs.element).max() ?? 0, rbottom = ys(rhs.element).max() ?? 0
            if lbottom != rbottom { return lbottom < rbottom }
            let ltop = ys(lhs.element).min() ?? 0, rtop = ys(rhs.element).min() ?? 0
            return ltop == rtop ? lhs.offset < rhs.offset : ltop < rtop
        }.map(\.element)
        for polygon in opaque + polygons.filter({ $0.translucent }) {
            rasterizeScanlines(polygon.vertices, points: polygon.points, texture: polygon.texture, polygonID: polygon.polygonID,
                atlasOrigin: polygon.atlasOrigin, buffer: &buffer)
        }
        return image(buffer, unblended: unblended, unblendedMask: unblendedMask, underlay: underlay, brightness: brightness)
    }

    /// NNS_G2dSetupSoftwareSpriteCamera's projection (G3_OrthoW 0…192, 0…256, scaleW 1024) applied to
    /// a picture's screen-space corners, then the reference core's single-precision clip against the
    /// four screen edges and its viewport transform truncated to 1/16 pixel.
    private static func pokepicReferencePoints(_ vertices: [Vertex], clipZ: Float, texture: Texture,
                                               atlasOrigin: (u: Int, v: Int)) -> [ReferenceEdge.Point] {
        struct Clip { var c: [Float]; var u: Float; var v: Float }
        let w: Float = 1024
        var polygon = vertices.map { vertex -> Clip in
            let x = Int64((vertex.x * 4096).rounded()), y = Int64((vertex.y * 4096).rounded())
            let clipX = ((x * 32768) >> 12) - 4_194_304, clipY = ((y * -43691) >> 12) + 4_194_304
            return Clip(c: [Float(clipX) / 4096, Float(clipY) / 4096, w],
                u: Float(vertex.u * Double(texture.width)) + Float(atlasOrigin.u),
                v: Float(vertex.v * Double(texture.height)) + Float(atlasOrigin.v))
        }
        for (axis, sign) in [(0, Float(-1)), (0, 1), (1, -1), (1, 1)] {
            func outside(_ p: Clip) -> Bool { sign < 0 ? p.c[axis] < -p.c[2] : p.c[axis] > p.c[2] }
            guard polygon.contains(where: outside) else { continue }
            func intersection(inside a: Clip, outside b: Clip) -> Clip {
                let wa = sign < 0 ? -a.c[2] : a.c[2], wb = sign < 0 ? -b.c[2] : b.c[2]
                let t = (a.c[axis] - wa) / ((wb - wa) - (b.c[axis] - a.c[axis]))
                func mix(_ from: Float, _ to: Float) -> Float { from + (to - from) * t }
                var result = Clip(c: (0..<3).map { mix(a.c[$0], b.c[$0]) }, u: mix(a.u, b.u), v: mix(a.v, b.v))
                result.c[axis] = sign < 0 ? -result.c[2] : result.c[2]
                return result
            }
            var clipped: [Clip] = []
            for index in polygon.indices {
                let from = polygon[index], to = polygon[(index + 1) % polygon.count]
                switch (outside(from), outside(to)) {
                case (false, false): clipped.append(to)
                case (false, true): clipped.append(intersection(inside: from, outside: to))
                case (true, false): clipped.append(intersection(inside: to, outside: from)); clipped.append(to)
                case (true, true): break
                }
            }
            polygon = clipped
            guard polygon.count >= 3 else { return [] }
        }
        return polygon.map { p in
            let x = (p.c[0] + p.c[2]) / (2 * p.c[2]) * 256
            let y = 192 - (p.c[1] + p.c[2]) / (2 * p.c[2]) * 192
            return ReferenceEdge.Point(x: Int(16 * x), y: Int(16 * y), u: p.u / p.c[2], v: p.v / p.c[2], reciprocal: 1 / p.c[2],
                z: (clipZ + p.c[2]) / (2 * p.c[2]))
        }
    }

    /// The reference geometry path after the position matrix: the 20.12 projection multiply with a
    /// truncating shift, then single-precision homogeneous clipping (left, right, bottom, top, near,
    /// far), divide and viewport transform, truncated to 1/16 pixel.
    private static func referencePoints(view: [HGSSParticleSimulation.Vector], scale: (x: Int64, y: Int64),
                                        depth: DepthTransform, textureWidth: Int, textureHeight: Int) -> [ReferenceEdge.Point] {
        struct Clip { var c: [Float]; var u: Float; var v: Float }
        let uv: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
        var polygon = zip(view, uv).map { position, uv -> Clip in
            let x = Int64(position.x.rounded(.down)), y = Int64(position.y.rounded(.down)), z = Int64(position.z.rounded(.down))
            let w = depth.perspective ? -z : 4096
            let clip = [(x * scale.x) >> 12, (y * scale.y) >> 12, ((z * depth.zz) >> 12) + depth.zw, w]
            return Clip(c: clip.map { Float($0) / 4096 }, u: uv.0 * Float(textureWidth), v: uv.1 * Float(textureHeight))
        }
        for (axis, sign) in [(0, Float(-1)), (0, 1), (1, -1), (1, 1), (2, -1), (2, 1)] {
            func outside(_ p: Clip) -> Bool { sign < 0 ? p.c[axis] < -p.c[3] : p.c[axis] > p.c[3] }
            guard polygon.contains(where: outside) else { continue }
            func intersection(inside a: Clip, outside b: Clip) -> Clip {
                let wa = sign < 0 ? -a.c[3] : a.c[3], wb = sign < 0 ? -b.c[3] : b.c[3]
                let t = (a.c[axis] - wa) / ((wb - wa) - (b.c[axis] - a.c[axis]))
                func mix(_ from: Float, _ to: Float) -> Float { from + (to - from) * t }
                var result = Clip(c: (0..<4).map { mix(a.c[$0], b.c[$0]) }, u: mix(a.u, b.u), v: mix(a.v, b.v))
                result.c[axis] = sign < 0 ? -result.c[3] : result.c[3]
                return result
            }
            var clipped: [Clip] = []
            for index in polygon.indices {
                let from = polygon[index], to = polygon[(index + 1) % polygon.count]
                switch (outside(from), outside(to)) {
                case (false, false): clipped.append(to)
                case (false, true): clipped.append(intersection(inside: from, outside: to))
                case (true, false): clipped.append(intersection(inside: to, outside: from)); clipped.append(to)
                case (true, true): break
                }
            }
            polygon = clipped
            guard polygon.count >= 3 else { return [] }
        }
        return polygon.map { p in
            let w: Float = p.c[3] != 0 ? p.c[3] : 0.00000001
            let x = (p.c[0] + w) / (2 * w) * 256
            let y = 192 - (p.c[1] + w) / (2 * w) * 192
            return ReferenceEdge.Point(x: Int(16 * x), y: Int(16 * y), u: p.u / w, v: p.v / w, reciprocal: 1 / w,
                z: (p.c[2] + w) / (2 * w))
        }
    }

    /// One polygon edge of the reference rasterizer: 28.4 fixed-point X DDA and
    /// single-precision interpolants stepped once per scanline, without an X prestep.
    private struct ReferenceEdge {
        var x = 0, xStep = 0, numerator = 0, denominator = 1, errorTerm = 0
        var y = 0, height = 0
        var u: Float = 0, v: Float = 0, reciprocal: Float = 0
        var uStep: Float = 0, vStep: Float = 0, reciprocalStep: Float = 0
        var z: Float = 0, zStep: Float = 0

        struct Point {
            var x: Int, y: Int // 28.4 fixed point
            var u: Float, v: Float, reciprocal: Float
            var z: Float // viewport depth 0…1, interpolated linearly in screen space
        }

        private static func ceiling(_ value: Int) -> Int { Int((Double(value) / 16).rounded(.up)) }
        private static func floorDivMod(_ numerator: Int, _ denominator: Int) -> (Int, Int) {
            var quotient = numerator / denominator, remainder = numerator % denominator
            if remainder < 0 { quotient -= 1; remainder += denominator }
            return (quotient, remainder)
        }

        init(top: Point, bottom: Point) {
            y = Self.ceiling(top.y)
            height = Self.ceiling(bottom.y) - y
            x = Self.ceiling(top.x)
            let width = Self.ceiling(bottom.x) - x
            guard height != 0 || width != 0 else {
                xStep = 1; u = top.u; v = top.v; reciprocal = top.reciprocal; z = top.z
                return
            }
            var dN = bottom.y - top.y
            let dM = bottom.x - top.x
            if dN != 0 {
                (x, errorTerm) = Self.floorDivMod(dM * 16 * y - dM * top.y + dN * top.x - 1 + dN * 16, dN * 16)
                (xStep, numerator) = Self.floorDivMod(dM * 16, dN * 16)
                denominator = dN * 16
            } else {
                xStep = width; dN = 1
            }
            let prestep = Float(y * 16 - top.y) / 16
            let dy = 1 / (Float(dN) / 16)
            uStep = dy * (bottom.u - top.u); u = top.u + prestep * uStep
            vStep = dy * (bottom.v - top.v); v = top.v + prestep * vStep
            reciprocalStep = dy * (bottom.reciprocal - top.reciprocal)
            reciprocal = top.reciprocal + prestep * reciprocalStep
            zStep = dy * (bottom.z - top.z); z = top.z + prestep * zStep
        }

        mutating func step() {
            x += xStep; y += 1; height -= 1
            u += uStep; v += vStep; reciprocal += reciprocalStep; z += zStep
            errorTerm += numerator
            if errorTerm >= denominator { x += 1; errorTerm -= denominator }
        }
    }

    /// Port of the pinned reference core's convex polygon walk. Vertices are
    /// truncated to 1/16 pixel; texture coordinates accumulate in single precision.
    private static func rasterizeScanlines(_ vertices: [Vertex], points prepared: [ReferenceEdge.Point]? = nil,
                                           texture: Texture, polygonID: Int,
                                           atlasOrigin: (u: Int, v: Int) = (0, 0),
                                           buffer: inout [Pixel]) {
        var points: [ReferenceEdge.Point]
        let area: Double
        if let prepared {
            points = prepared
            area = points.indices.reduce(0.0) { sum, index in
                let a = points[index], b = points[(index + 1) % points.count]
                return sum + Double(a.x * b.y - b.x * a.y)
            }
            guard area != 0 else { return }
        } else {
            guard vertices.count >= 3 else { return }
            // DS screen Y points down: the source XY billboard's clockwise winding is front-facing.
            area = vertices.indices.reduce(0.0) { sum, index in
                let a = vertices[index], b = vertices[(index + 1) % vertices.count]
                return sum + a.x * b.y - b.x * a.y
            }
            guard area != 0 else { return }
            points = vertices.map {
                ReferenceEdge.Point(x: Int(Float($0.x) * 16), y: Int(Float($0.y) * 16),
                    u: Float($0.u * Double(texture.width)) + Float(atlasOrigin.u),
                    v: Float($0.v * Double(texture.height)) + Float(atlasOrigin.v),
                    reciprocal: Float($0.reciprocal), z: Float($0.z))
            }
            points = clippedToViewport(points)
        }
        guard points.count >= 3 else { return }
        let count = points.count
        // Increasing indices follow the right-hand chain from the top vertex.
        if area < 0 { points.reverse() }
        var rotations = 0
        while points.dropFirst().contains(where: { $0.y < points[0].y }), rotations < count {
            points.append(points.removeFirst()); rotations += 1
        }
        rotations = 0
        while points[0].y == points[1].y, points[0].x > points[1].x, rotations < count {
            points.append(points.removeFirst()); rotations += 1
        }
        var leftIndex = count, rightIndex = 0
        var left = ReferenceEdge(top: points[0], bottom: points[count - 1])
        var right = ReferenceEdge(top: points[0], bottom: points[1])
        while true {
            for _ in 0..<max(0, min(left.height, right.height)) {
                drawScanline(left: left, right: right, texture: texture, polygonID: polygonID, atlasOrigin: atlasOrigin,
                    frontFacing: area > 0, buffer: &buffer)
                left.step(); right.step()
            }
            let rightDone = right.height <= 0, leftDone = left.height <= 0
            guard rightDone || leftDone else { return }
            if rightDone { rightIndex += 1 }
            if leftDone { leftIndex -= 1 }
            guard leftIndex > rightIndex + 1 else { return }
            if leftDone { left = ReferenceEdge(top: points[leftIndex % count], bottom: points[leftIndex - 1]) }
            if rightDone { right = ReferenceEdge(top: points[rightIndex], bottom: points[rightIndex + 1]) }
        }
    }

    /// The geometry engine clips a polygon to the viewport before rasterizing it, so an
    /// off-screen vertex is replaced by one on the screen edge whose texture coordinates were
    /// interpolated once in single precision. Walking from the unclipped vertex instead
    /// accumulates a different rounding and moves texel row boundaries.
    private static func clippedToViewport(_ points: [ReferenceEdge.Point]) -> [ReferenceEdge.Point] {
        var result = points
        // Reference clipper order: left, right, bottom, top.
        for (vertical, limit, keepsBelow) in [(false, 0, false), (false, 256 * 16, true), (true, 192 * 16, true), (true, 0, false)] {
            func coordinate(_ point: ReferenceEdge.Point) -> Int { vertical ? point.y : point.x }
            func inside(_ point: ReferenceEdge.Point) -> Bool { keepsBelow ? coordinate(point) <= limit : coordinate(point) >= limit }
            guard !result.allSatisfy(inside) else { continue }
            func intersection(inside a: ReferenceEdge.Point, outside b: ReferenceEdge.Point) -> ReferenceEdge.Point {
                let distance = Float(coordinate(a) - limit)
                let t = distance / (distance - Float(coordinate(b) - limit))
                func mix(_ from: Float, _ to: Float) -> Float { from + t * (to - from) }
                var point = ReferenceEdge.Point(x: Int(mix(Float(a.x), Float(b.x))), y: Int(mix(Float(a.y), Float(b.y))),
                    u: mix(a.u, b.u), v: mix(a.v, b.v), reciprocal: mix(a.reciprocal, b.reciprocal),
                    z: a.z + t * (b.z - a.z))
                if vertical { point.y = limit } else { point.x = limit }
                return point
            }
            var clipped: [ReferenceEdge.Point] = []
            for index in result.indices {
                let previous = result[(index + result.count - 1) % result.count], current = result[index]
                switch (inside(previous), inside(current)) {
                case (true, true): clipped.append(current)
                case (true, false): clipped.append(intersection(inside: previous, outside: current))
                case (false, true): clipped.append(intersection(inside: current, outside: previous)); clipped.append(current)
                case (false, false): break
                }
            }
            result = clipped
            guard result.count >= 3 else { return [] }
        }
        return result
    }

    /// The reference core's Z-buffer value: the single-precision viewport depth scaled by 0x3FFFFF,
    /// truncated and shifted into 24 bits. It differs from the hardware's
    /// ((clipZ × 0x4000 / w) + 0x3FFF) × 0x200 in its low bits and, for a clipped vertex, in
    /// interpolating clip Z rather than viewport Z (move 239's band behind the target picture).
    private static func referenceDepth(_ z: Float) -> Int32 {
        let scaled = z * 4_194_303
        guard scaled > -1 else { return .max }
        return Int32(min(Float(Int32.max >> 2), scaled.rounded(.towardZero))) << 2
    }

    private static func drawScanline(left: ReferenceEdge, right: ReferenceEdge, texture: Texture, polygonID: Int,
                                     atlasOrigin: (u: Int, v: Int),
                                     frontFacing: Bool, buffer: inout [Pixel]) {
        guard (0..<192).contains(left.y) else { return }
        var x = left.x, width = right.x - left.x
        guard width > 0 else { return }
        let inverseWidth = 1 / Float(width)
        let du = (right.u - left.u) * inverseWidth, dv = (right.v - left.v) * inverseWidth
        let dr = (right.reciprocal - left.reciprocal) * inverseWidth
        let dz = (right.z - left.z) * inverseWidth
        var u = left.u, v = left.v, reciprocal = left.reciprocal, z = left.z
        if x < 0 {
            let skipped = Float(-x)
            u += du * skipped; v += dv * skipped; reciprocal += dr * skipped; z += dz * skipped
            width += x; x = 0
        }
        width = min(width, 256 - x)
        while width > 0 {
            let w = 1 / reciprocal
            let sx = min(texture.width - 1, max(0, Int((u * w).rounded(.down)) - atlasOrigin.u))
            let sy = min(texture.height - 1, max(0, Int((v * w).rounded(.down)) - atlasOrigin.v))
            buffer[left.y * 256 + x].plot(color: texture.pixels[sy * texture.width + sx],
                depth: referenceDepth(z), polygonID: polygonID, frontFacing: frontFacing)
            x += 1; width -= 1
            u += du; v += dv; reciprocal += dr; z += dz
        }
    }

    /// While BLDCNT is in a brightness mode BG0 is not a blend target, so a translucent 3D
    /// pixel replaces the layer beneath it instead of blending with it.
    /// `unblendedMask` marks the pixels whose layer beneath is not a second blend target.
    /// `underlay` is the 256×192 RGBA 2D screen beneath BG0. With it a translucent pixel is resolved
    /// like the hardware, (source6 × (alpha + 1) + target5 × 2 × (31 − alpha)) >> 6, and written opaque.
    /// `brightness` is the BLDY coefficient of the plane, −16…16: colour + ((31 − colour) × b >> 4)
    /// upwards and colour − (colour × b >> 4) downwards on the five-bit result (move 212 capture).
    private static func image(_ pixels: [Pixel], unblended: Bool, unblendedMask: [Bool]? = nil, underlay: [UInt8]? = nil, brightness: Int = 0) -> NSImage? {
        var rgba = [UInt8](repeating: 0, count: pixels.count * 4)
        let amount = min(16, abs(brightness))
        func lit(_ c5: Int) -> Int { brightness > 0 ? c5 + (((31 - c5) * amount) >> 4) : brightness < 0 ? c5 - ((c5 * amount) >> 4) : c5 }
        for (index, pixel) in pixels.enumerated() {
            let color = pixel.color
            let opaque = unblended || (unblendedMask.map { $0.indices.contains(index) && $0[index] } ?? false)
            let alpha = opaque && color >> 24 != 0 ? 31 : Int(color >> 24)
            // BG0 blends over the 2D layers with (alpha + 1) / 32, as measured on the move 466 capture.
            let weight = alpha == 0 ? 0 : alpha + 1
            if let underlay, underlay.count == pixels.count * 4, alpha > 0, alpha < 31 {
                for (channel, shift) in [0, 8, 16].enumerated() {
                    let target = (Int(underlay[index * 4 + channel]) * 31 + 127) / 255
                    let c5 = lit((Int((color >> shift) & 63) * weight + (target << 1) * (32 - weight)) >> 6)
                    rgba[index * 4 + channel] = UInt8(channel == 1 ? ((c5 << 1) | (c5 >> 4)) * 255 / 63 : c5 * 255 / 31)
                }
                rgba[index * 4 + 3] = 255
                continue
            }
            for (channel, shift) in [0, 8, 16].enumerated() {
                let component = Int((color >> shift) & 63)
                // CGImage stores premultipliedRGBA; DS's color itself remains straight.
                // The display is 5 bits per channel; green is widened to 6 by repeating its top bit.
                let c5 = lit(component >> 1)
                let value = channel == 1 ? ((c5 << 1) | (c5 >> 4)) * 255 / 63 : c5 * 255 / 31
                rgba[index * 4 + channel] = UInt8((value * weight + 16) / 32)
            }
            rgba[index * 4 + 3] = UInt8((weight * 255 + 16) / 32)
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: 256, height: 192, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 1024, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: 512, height: 384))
    }
}
