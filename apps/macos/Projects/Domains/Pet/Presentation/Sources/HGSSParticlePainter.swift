import AppKit
import CoreImage
import SwiftUI

@MainActor
struct HGSSParticlePainter {
    private static let imageContext = CIContext(options: [.cacheIntermediates: false])

    struct Prepared {
        let vertices: [HGSSParticleSimulation.Vector]
        let image: NSImage
    }

    static func prepare(_ sample: HGSSParticleSimulation.Sample, program: HGSSOriginalMoveEffects.Program,
                        emitter: HGSSOriginalMoveEffects.Emitter, projection: HGSSParticleProjection,
                        mirror: Bool, bundle: Bundle) -> Prepared? {
        let particle = sample.particle
        guard particle.opacity > 0, program.textures.indices.contains(particle.texture) else { return nil }
        let childFlags = particle.isChild ? emitter.child?[0] ?? 0 : 0
        let drawType = particle.isChild ? (childFlags >> 7) & 3 : (emitter.flags >> 4) & 3
        let rotationAxis = particle.isChild ? (childFlags >> 9) & 3 : (emitter.flags >> 17) & 3
        let referencePlane = particle.isChild ? (childFlags >> 11) & 1 : (emitter.flags >> 19) & 1
        let textureOptions = particle.isChild ? emitter.childTexture : nil
        let origin = particle.emitterPosition
        var position = origin + particle.position
        var velocity = particle.velocity
        if mirror { position.x = -position.x; velocity.x = -velocity.x }
        guard let vertices = projection.viewQuad(position: position, velocity: velocity,
            baseScale: particle.scale, aspectRatio: emitter.aspectRatio,
            animationScale: particle.animatedScale, scaleDirection: emitter.scaleDirection,
            rotation: mirror ? -particle.rotation : particle.rotation, drawType: drawType,
            dbbScale: emitter.dbbScale, polygonRotationAxis: rotationAxis, referencePlane: referencePlane,
            polygonOffset: particle.isChild ? [0, 0] : emitter.polygonOffset,
            faceEmitter: textureOptions.map { $0[4] != 0 } ?? emitter.faceEmitter,
            localPosition: particle.position, useViewSpace: emitter.flags & (1 << 23) != 0,
            emitterBasePosition: HGSSParticleSimulation.Vector(emitter.basePosition), isChild: particle.isChild),
            let image = HGSSOriginalTextureCache.shared.image(program.textures[particle.texture], color: HGSSParticleTextureSampler.vertexColor(particle.color),
                tileS: textureOptions?[0] ?? emitter.tileS, tileT: textureOptions?[1] ?? emitter.tileT,
                parameter: program.textureParameters?[particle.texture],
                flipS: (textureOptions.map { $0[2] != 0 } ?? emitter.flipS) != mirror,
                flipT: textureOptions.map { $0[3] != 0 } ?? emitter.flipT,
                polygonAlpha: Int((particle.opacity * 31).rounded()), bundle: bundle) else { return nil }
        return Prepared(vertices: vertices, image: image)
    }

    static func draw(_ sample: HGSSParticleSimulation.Sample, program: HGSSOriginalMoveEffects.Program, emitter: HGSSOriginalMoveEffects.Emitter,
                     projection: HGSSParticleProjection, mirror: Bool,
                     context: inout GraphicsContext, bundle: Bundle) {
        guard let prepared = prepare(sample, program: program, emitter: emitter, projection: projection,
            mirror: mirror, bundle: bundle) else { return }
        let vertices = prepared.vertices, image = prepared.image
        var layer = context
        // Original GX_POLYGONMODE_MODULATE: tint RGB and alpha-compose, rather than additive glow.
        layer.blendMode = .normal
        // Texture and polygon alpha were combined with the native integer equation.
        layer.opacity = 1
        let corners = vertices.compactMap { projection.projectView($0) }
        if corners.count == vertices.count {
            draw(image, corners: corners, context: &layer)
        } else {
            let polygon = HGSSParticleClipping.clip(vertices, depths: projection.clipDepths)
            if let (raster, rect) = HGSSParticleClipping.rasterize(image, polygon: polygon, projection: projection) {
                layer.draw(Image(nsImage: raster).interpolation(.none), in: rect)
            }
        }
    }

    static func draw(_ image: NSImage, corners: [CGPoint], flipS: Bool = false, flipT: Bool = false,
                     context: inout GraphicsContext) {
        guard corners.count == 4 else { return }
        let tl = corners[0], tr = corners[1], br = corners[2], bl = corners[3]
        let predicted = CGPoint(x: tr.x + bl.x - tl.x, y: tr.y + bl.y - tl.y)
        let affineError = hypot(predicted.x - br.x, predicted.y - br.y)
        if affineError < 0.1 {
            var layer = context
            layer.concatenate(CGAffineTransform(a: tr.x - tl.x, b: tr.y - tl.y,
                c: bl.x - tl.x, d: bl.y - tl.y, tx: tl.x, ty: tl.y))
            layer.translateBy(x: flipS ? 1 : 0, y: flipT ? 1 : 0)
            layer.scaleBy(x: flipS ? -1 : 1, y: flipT ? -1 : 1)
            layer.draw(Image(nsImage: image).interpolation(.none), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        } else {
            // Actual 3D polygons can be trapezoids. Preserve all four projected vertices.
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let minX = floor(corners.map(\.x).min()!), maxX = ceil(corners.map(\.x).max()!)
            let minY = floor(corners.map(\.y).min()!), maxY = ceil(corners.map(\.y).max()!)
            guard maxX > minX, maxY > minY else { return }
            let order = flipS ? [tr, tl, bl, br] : [tl, tr, br, bl]
            let points = flipT ? [order[3], order[2], order[1], order[0]] : order
            func vector(_ p: CGPoint) -> CIVector { CIVector(x: p.x - minX, y: maxY - p.y) }
            let filter = CIFilter(name: "CIPerspectiveTransform", parameters: [
                kCIInputImageKey: CIImage(cgImage: cg).samplingNearest(),
                "inputTopLeft": vector(points[0]), "inputTopRight": vector(points[1]),
                "inputBottomRight": vector(points[2]), "inputBottomLeft": vector(points[3])
            ])
            guard let output = filter?.outputImage,
                  let warped = imageContext.createCGImage(output, from: CGRect(x: 0, y: 0, width: maxX - minX, height: maxY - minY)) else { return }
            context.draw(Image(nsImage: NSImage(cgImage: warped, size: .zero)).interpolation(.none),
                in: CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
        }
    }
}

/// GX sampler coordinates: negative texture extents are not a whole-image flip
/// when the source texture uses clamp or mirrored repeat.
enum HGSSParticleTextureSampler {
    /// GX_POLYGONMODE_MODULATE works in RGB6/alpha5. The exported PNG retains
    /// each source RGB5/alpha value losslessly, so recover them before arithmetic.
    static func modulate(_ texel: [Int], vertexColor: Int, polygonAlpha: Int) -> [Int] {
        func expand(_ channel: Int) -> Int { channel == 0 ? 0 : (channel << 1) + 1 }
        let rgb = (0..<3).map { channel -> Int in
            let texture5 = (texel[channel] * 31 + 127) / 255
            let vertex5 = (vertexColor >> (channel * 5)) & 31
            let value6 = ((expand(texture5) + 1) * (expand(vertex5) + 1) - 1) >> 6
            return (value6 * 255 + 31) / 63
        }
        let textureAlpha = (texel[3] * 31 + 127) / 255
        let alpha = ((textureAlpha + 1) * (polygonAlpha + 1) - 1) >> 5
        return rgb + [(alpha * 255 + 15) / 31]
    }

    /// Every SPL draw function multiplies5-bit particle and emitter channels,
    /// then shifts by5. Even the default white emitter therefore maps31 to30.
    static func vertexColor(_ particle: Int, emitter: Int = 32767) -> Int {
        let r = ((particle & 31) * (emitter & 31)) >> 5
        let g = (((particle >> 5) & 31) * ((emitter >> 5) & 31)) >> 5
        let b = (((particle >> 10) & 31) * ((emitter >> 10) & 31)) >> 5
        return r | (g << 5) | (b << 10)
    }

    static func index(_ pixel: Int, dimension: Int, repeats: Bool, mirrors: Bool, negative: Bool) -> Int {
        let coordinate = negative ? -pixel - 1 : pixel
        guard repeats else { return min(dimension - 1, max(0, coordinate)) }
        let tile = Int(floor(Double(coordinate) / Double(dimension)))
        let within = coordinate - tile * dimension
        return mirrors && tile & 1 != 0 ? dimension - 1 - within : within
    }
}
