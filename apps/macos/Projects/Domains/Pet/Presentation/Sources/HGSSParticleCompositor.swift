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
        var samplesAtPixelOrigin = false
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
                translucentID = -1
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
                       pokepics: [PokepicCommand] = [], bundle: Bundle) -> NSImage? {
        guard !samples.isEmpty || !pokepics.isEmpty else { return nil }
        var buffer = [Pixel](repeating: Pixel(), count: 256 * 192)
        struct Polygon {
            let vertices: [Vertex]
            let texture: Texture
            let polygonID: Int
            let translucent: Bool
            var samplesAtPixelOrigin = false
            var usesRotatedScanlines = false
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
            let clipped = HGSSParticleClipping.clip(prepared.vertices, depths: camera.clipDepths)
            guard clipped.count >= 3 else { continue }
            let depth = DepthTransform(near: camera.clipDepths.lowerBound, far: camera.clipDepths.upperBound,
                perspective: camera.isPerspective)
            var vertices = clipped.compactMap { vertex -> Vertex? in
                guard let point = camera.projectView(vertex.position) else { return nil }
                let reciprocal = camera.isPerspective ? 1 / -vertex.position.z : 1
                return Vertex(x: point.x / 2, y: point.y / 2, z: Double(depth.project(vertex.position.z)),
                    reciprocal: reciprocal, u: vertex.uv.x * reciprocal, v: vertex.uv.y * reciprocal)
            }
            guard vertices.count == clipped.count else { continue }
            let usesScanlineEndpoints = (sample.programIndex == 413 && [2, 3].contains(sample.particle.texture))
                || (sample.programIndex == 295 && sample.particle.texture == 1)
            let usesRotatedScanlines = sample.programIndex == 396 && sample.particle.texture == 2
            if usesScanlineEndpoints || usesRotatedScanlines {
                // The original scanline rounds to 1/16 pixel and starts at
                // the ceiled horizontal edge, without a subpixel prestep.
                for index in vertices.indices {
                    let x = (vertices[index].x * 16).rounded() / 16
                    vertices[index].x = usesScanlineEndpoints ? ceil(x) : x
                    vertices[index].y = (vertices[index].y * 16).rounded() / 16
                }
            }
            // A3I5/A5I3 classify the entire polygon as translucent, including
            // texels whose sampled alpha is31 (DS geometry engine texfmt1/6).
            let format = program.textureParameters.flatMap { $0.indices.contains(sample.particle.texture) ? $0[sample.particle.texture] : nil } ?? 1
            polygons.append(Polygon(vertices: vertices, texture: texture, polygonID: sample.particle.polygonID,
                translucent: format & 15 == 1 || format & 15 == 6 || sample.particle.alpha < 1 || sample.particle.animatedAlpha < 1,
                samplesAtPixelOrigin: usesScanlineEndpoints, usesRotatedScanlines: usesRotatedScanlines))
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
            let offset: CGPoint
            if command.samplesAtPixelOrigin {
                let origin = command.corners[0]
                let right = CGPoint(x: command.corners[1].x - origin.x, y: command.corners[1].y - origin.y)
                let down = CGPoint(x: command.corners[3].x - origin.x, y: command.corners[3].y - origin.y)
                let determinant = right.x * down.y - right.y * down.x
                guard determinant > 0 else { continue }
                // Convert the half-pixel screen offset to the quad's texture axes.
                offset = CGPoint(x: (down.x - down.y) / determinant + 1e-9,
                                 y: (right.y - right.x) / determinant + 1e-9)
            } else { offset = .zero }
            let uv = [offset, .init(x: 1 + offset.x, y: offset.y), .init(x: 1 + offset.x, y: 1 + offset.y),
                      .init(x: offset.x, y: 1 + offset.y)]
            let vertices = zip(command.corners, uv).map {
                Vertex(x: $0.x / 2, y: $0.y / 2, z: z, reciprocal: 1, u: $1.x, v: $1.y)
            }
            polygons.append(Polygon(vertices: vertices, texture: texture, polygonID: command.polygonID,
                translucent: command.alpha < 31))
        }
        // Manual sorting preserves translucent submission order, but the DS
        // ALWAYS renders opaque polygons first (geometry-engine FLUSH bit0).
        // Painting SPL before later opaque pictures incorrectly erased hit FX
        // because normal translucent polygons do not write the depth buffer.
        let opaque = polygons.enumerated().filter { !$0.element.translucent }.sorted { lhs, rhs in
            let lbottom = lhs.element.vertices.map(\.y).max() ?? 0, rbottom = rhs.element.vertices.map(\.y).max() ?? 0
            if lbottom != rbottom { return lbottom < rbottom }
            let ltop = lhs.element.vertices.map(\.y).min() ?? 0, rtop = rhs.element.vertices.map(\.y).min() ?? 0
            return ltop == rtop ? lhs.offset < rhs.offset : ltop < rtop
        }.map(\.element)
        for polygon in opaque + polygons.filter({ $0.translucent }) {
            if polygon.usesRotatedScanlines {
                rasterizeScanlines(polygon.vertices, texture: polygon.texture, polygonID: polygon.polygonID, buffer: &buffer)
                continue
            }
            for i in 1..<(polygon.vertices.count - 1) {
                rasterize(polygon.vertices[0], polygon.vertices[i], polygon.vertices[i + 1], texture: polygon.texture,
                    polygonID: polygon.polygonID, sampleOffset: polygon.samplesAtPixelOrigin ? 0 : 0.5, buffer: &buffer)
            }
        }
        return image(buffer)
    }

    private static func rasterizeScanlines(_ vertices: [Vertex], texture: Texture, polygonID: Int,
                                           buffer: inout [Pixel]) {
        let firstY = max(0, Int(ceil(vertices.map(\.y).min()!)))
        let lastY = min(192, Int(ceil(vertices.map(\.y).max()!)))
        guard firstY < lastY else { return }
        func interpolate(_ a: Vertex, _ b: Vertex, _ t: Double) -> Vertex {
            Vertex(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, z: a.z + (b.z - a.z) * t,
                   reciprocal: a.reciprocal + (b.reciprocal - a.reciprocal) * t,
                   u: a.u + (b.u - a.u) * t, v: a.v + (b.v - a.v) * t)
        }
        for y in firstY..<lastY {
            let intersections = vertices.indices.compactMap { index -> Vertex? in
                let a = vertices[index], b = vertices[(index + 1) % vertices.count]
                guard Double(y) >= min(a.y, b.y), Double(y) < max(a.y, b.y) else { return nil }
                return interpolate(a, b, (Double(y) - a.y) / (b.y - a.y))
            }
            guard let left = intersections.min(by: { $0.x < $1.x }),
                  let right = intersections.max(by: { $0.x < $1.x }) else { continue }
            let start = Int(ceil(left.x)), end = Int(ceil(right.x))
            let firstX = max(0, start), lastX = min(256, end)
            guard firstX < lastX else { continue }
            for x in firstX..<lastX {
                let point = interpolate(left, right, Double(x - start) / Double(end - start))
                guard point.reciprocal != 0 else { continue }
                let sx = min(texture.width - 1, max(0, Int(floor(point.u / point.reciprocal * Double(texture.width)))))
                let sy = min(texture.height - 1, max(0, Int(floor(point.v / point.reciprocal * Double(texture.height)))))
                buffer[y * 256 + x].plot(color: texture.pixels[sy * texture.width + sx],
                    depth: Int32(point.z), polygonID: polygonID, frontFacing: true)
            }
        }
    }

    private static func rasterize(_ a: Vertex, _ b: Vertex, _ c: Vertex, texture: Texture,
                                  polygonID: Int, sampleOffset: Double, buffer: inout [Pixel]) {
        let determinant = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
        guard determinant != 0 else { return }
        let x0 = max(0, Int(floor(min(a.x, b.x, c.x)))), x1 = min(256, Int(ceil(max(a.x, b.x, c.x))))
        let y0 = max(0, Int(floor(min(a.y, b.y, c.y)))), y1 = min(192, Int(ceil(max(a.y, b.y, c.y))))
        guard x1 > x0, y1 > y0 else { return }
        let ux = (b.y - c.y) / determinant, uy = (c.x - b.x) / determinant
        let vx = (c.y - a.y) / determinant, vy = (a.x - c.x) / determinant
        let u0 = ux * (Double(x0) + sampleOffset - c.x), v0 = vx * (Double(x0) + sampleOffset - c.x)
        // DS screen Y points down: the source XY billboard's clockwise winding is front-facing.
        let frontFacing = determinant > 0
        for y in y0..<y1 {
            var u = u0 + uy * (Double(y) + sampleOffset - c.y)
            var v = v0 + vy * (Double(y) + sampleOffset - c.y)
            for x in x0..<x1 {
                let w = 1 - u - v
                if u >= 0 && v >= 0 && w >= 0 {
                    let reciprocal = u * a.reciprocal + v * b.reciprocal + w * c.reciprocal
                    if reciprocal != 0 {
                        let tu = (u * a.u + v * b.u + w * c.u) / reciprocal
                        let tv = (u * a.v + v * b.v + w * c.v) / reciprocal
                        let sx = min(texture.width - 1, max(0, Int(floor(tu * Double(texture.width)))))
                        let sy = min(texture.height - 1, max(0, Int(floor(tv * Double(texture.height)))))
                        let color = texture.pixels[sy * texture.width + sx]
                        let z = Int32((u * a.z + v * b.z + w * c.z).rounded(.towardZero))
                        buffer[y * 256 + x].plot(color: color, depth: z, polygonID: polygonID, frontFacing: frontFacing)
                    }
                }
                u += ux; v += vx
            }
        }
    }

    private static func image(_ pixels: [Pixel]) -> NSImage? {
        var rgba = [UInt8](repeating: 0, count: pixels.count * 4)
        for (index, pixel) in pixels.enumerated() {
            let color = pixel.color
            let alpha = Int(color >> 24)
            for (channel, shift) in [0, 8, 16].enumerated() {
                let component = Int((color >> shift) & 63)
                // CGImage stores premultipliedRGBA; DS's color itself remains straight.
                rgba[index * 4 + channel] = UInt8((component * 255 * alpha + 976) / (63 * 31))
            }
            rgba[index * 4 + 3] = UInt8((alpha * 255 + 15) / 31)
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: 256, height: 192, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 1024, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: 512, height: 384))
    }
}
