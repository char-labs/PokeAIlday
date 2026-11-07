import AppKit

/// Nitro's homogeneous depth clipping preserves texture attributes on the new
/// edges. UVs are subsequently interpolated with reciprocal depth by the rasterizer.
enum HGSSParticleClipping {
    typealias Vector = HGSSParticleSimulation.Vector
    struct Vertex {
        var position: Vector
        var uv: CGPoint
    }

    static func clip(_ positions: [Vector], depths: ClosedRange<Double>) -> [Vertex] {
        guard positions.count == 4 else { return [] }
        let uv = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        var polygon = zip(positions, uv).map { Vertex(position: $0, uv: $1) }
        for (plane, near) in [(depths.lowerBound, true), (depths.upperBound, false)] {
            let input = polygon
            polygon = []
            guard var previous = input.last else { break }
            func inside(_ v: Vertex) -> Bool { near ? -v.position.z >= plane : -v.position.z <= plane }
            for current in input {
                if inside(previous) != inside(current) {
                    let t = (-plane - previous.position.z) / (current.position.z - previous.position.z)
                    polygon.append(Vertex(position: .init(x: previous.position.x + (current.position.x - previous.position.x) * t,
                        y: previous.position.y + (current.position.y - previous.position.y) * t, z: -plane),
                        uv: .init(x: previous.uv.x + (current.uv.x - previous.uv.x) * t,
                                  y: previous.uv.y + (current.uv.y - previous.uv.y) * t)))
                }
                if inside(current) { polygon.append(current) }
                previous = current
            }
        }
        return polygon
    }

    /// Returns perspective-correct UV at a pixel centre, or nil outside the triangle.
    static func textureCoordinate(at point: CGPoint, screen: [CGPoint], vertices: [Vertex], perspective: Bool) -> CGPoint? {
        guard screen.count == 3, vertices.count == 3 else { return nil }
        let a = screen[0], b = screen[1], c = screen[2]
        let determinant = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
        guard determinant != 0 else { return nil }
        let u = ((b.y - c.y) * (point.x - c.x) + (c.x - b.x) * (point.y - c.y)) / determinant
        let v = ((c.y - a.y) * (point.x - c.x) + (a.x - c.x) * (point.y - c.y)) / determinant
        let w = 1 - u - v
        guard u >= -0.0000001, v >= -0.0000001, w >= -0.0000001 else { return nil }
        let weights = zip([u, v, w], vertices).map { perspective ? $0 / (-$1.position.z) : $0 }
        let sum = weights.reduce(0, +)
        guard sum != 0 else { return nil }
        return CGPoint(x: zip(weights, vertices).reduce(0) { $0 + $1.0 * $1.1.uv.x } / sum,
                       y: zip(weights, vertices).reduce(0) { $0 + $1.0 * $1.1.uv.y } / sum)
    }

    /// Only near/far-clipped quads take this fallback; ordinary particles retain
    /// the existing affine/CI paths. Bounds are the original GPU viewport.
    @MainActor static func rasterize(_ image: NSImage, polygon: [Vertex], projection: HGSSParticleProjection) -> (NSImage, CGRect)? {
        guard polygon.count >= 3, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let screen = polygon.compactMap { projection.projectView($0.position) }
        guard screen.count == polygon.count else { return nil }
        let x0 = max(0, Int(floor(screen.map(\.x).min()!))), x1 = min(512, Int(ceil(screen.map(\.x).max()!)))
        let y0 = max(0, Int(floor(screen.map(\.y).min()!))), y1 = min(384, Int(ceil(screen.map(\.y).max()!)))
        guard x1 > x0, y1 > y0 else { return nil }
        let width = x1 - x0, height = y1 - y0
        let sourceWidth = cg.width, sourceHeight = cg.height
        var source = [UInt8](repeating: 0, count: sourceWidth * sourceHeight * 4)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let decoded = source.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: sourceWidth, height: sourceHeight,
                bitsPerComponent: 8, bytesPerRow: sourceWidth * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: sourceWidth, height: sourceHeight))
            return true
        }
        guard decoded else { return nil }
        var output = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height { for x in 0..<width {
            let point = CGPoint(x: Double(x0 + x) + 0.5, y: Double(y0 + y) + 0.5)
            for i in 1..<(polygon.count - 1) {
                guard let uv = textureCoordinate(at: point, screen: [screen[0], screen[i], screen[i + 1]],
                    vertices: [polygon[0], polygon[i], polygon[i + 1]], perspective: projection.isPerspective) else { continue }
                let sx = min(sourceWidth - 1, max(0, Int(floor(uv.x * Double(sourceWidth)))))
                let sy = min(sourceHeight - 1, max(0, Int(floor(uv.y * Double(sourceHeight)))))
                let from = (sy * sourceWidth + sx) * 4, to = (y * width + x) * 4
                output.replaceSubrange(to..<(to + 4), with: source[from..<(from + 4)])
                break
            }
        } }
        guard let provider = CGDataProvider(data: Data(output) as CFData),
              let result = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: info),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return (NSImage(cgImage: result, size: .zero), CGRect(x: x0, y: y0, width: width, height: height))
    }
}
