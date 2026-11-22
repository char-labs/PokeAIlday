import AppKit
import SceneKit
import simd

/// The trade sequence's 3D ball (`trade_psel`, member 27 of a/0/8/9) drawn with SceneKit from the geometry and
/// texture exported by `scripts/export-hgss-trade-artwork.py`. The DS renders it at screen resolution, so each
/// picture is rendered at the ball's size in DS pixels, without smoothing, and scaled up like every other layer.
@MainActor
final class HGSSTradeBallRenderer {
    private struct Model: Decodable {
        let positions: [Float]
        let normals: [Float]
        let uvs: [Float]
    }

    /// The model's radius in its own units (position scale 2.0 × 4.8).
    static let radius: Float = 9.6

    private let renderer: SCNRenderer
    private let ball = SCNNode()
    private var cache: [String: NSImage] = [:]
    let vertexCount: Int

    init?(bundle: Bundle) {
        func url(_ name: String, _ type: String) -> URL? {
            bundle.url(forResource: name, withExtension: type, subdirectory: "HGSSTradeArtwork") ?? bundle.url(forResource: name, withExtension: type)
        }
        guard let modelURL = url("trade-ball-model", "json"), let data = try? Data(contentsOf: modelURL),
              let model = try? JSONDecoder().decode(Model.self, from: data), !model.positions.isEmpty,
              model.positions.count % 9 == 0, model.normals.count == model.positions.count, model.uvs.count / 2 == model.positions.count / 3,
              let texture = url("trade-ball-texture", "png").flatMap(NSImage.init(contentsOf:)) else { return nil }
        vertexCount = model.positions.count / 3
        func vectors(_ values: [Float]) -> [SCNVector3] {
            stride(from: 0, to: values.count, by: 3).map { SCNVector3(CGFloat(values[$0]), CGFloat(values[$0 + 1]), CGFloat(values[$0 + 2])) }
        }
        let coordinates = stride(from: 0, to: model.uvs.count, by: 2).map { CGPoint(x: CGFloat(model.uvs[$0]), y: CGFloat(model.uvs[$0 + 1])) }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vectors(model.positions)), SCNGeometrySource(normals: vectors(model.normals)),
                                             SCNGeometrySource(textureCoordinates: coordinates)],
                                   elements: [SCNGeometryElement(indices: (0..<Int32(vertexCount)).map { $0 }, primitiveType: .triangles)])
        let material = SCNMaterial()
        material.diffuse.contents = texture
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.minificationFilter = .nearest
        material.diffuse.mipFilter = .none
        // The material repeats its texture in both directions (TEXIMAGE_PARAM 0x30000).
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.lightingModel = .lambert
        material.isDoubleSided = true
        geometry.materials = [material]
        ball.geometry = geometry

        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(ball)
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Double(Self.radius)
        camera.zNear = 1
        camera.zFar = 100
        let eye = SCNNode()
        eye.camera = camera
        eye.position = SCNVector3(0, 0, 50)
        scene.rootNode.addChildNode(eye)
        // Flat, bright shading with a soft key from the upper left, close to the DS toon table.
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 700
        let fill = SCNNode()
        fill.light = ambient
        scene.rootNode.addChildNode(fill)
        let key = SCNLight()
        key.type = .directional
        key.intensity = 500
        let sun = SCNNode()
        sun.light = key
        sun.eulerAngles = SCNVector3(-0.6, -0.5, 0)
        scene.rootNode.addChildNode(sun)

        renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
    }

    /// The ball `diameter` DS pixels wide, turned by the model's X → Y → Z angles (degrees) and seen from a camera
    /// pitched `pitch` degrees. Nil when the size is too small to draw or the renderer has no device.
    func image(diameter: Int, rotation: SIMD3<Double>, pitch: Double) -> NSImage? {
        guard diameter >= 1 else { return nil }
        // Whole degrees are finer than a DS frame of this spin can show.
        let key = "\(diameter)|\(Int(rotation.x.rounded()) % 360)|\(Int(rotation.y.rounded()) % 360)|\(Int(rotation.z.rounded()) % 360)|\(Int(pitch.rounded()))"
        if let cached = cache[key] { return cached }
        func turn(_ degrees: Double, _ axis: SIMD3<Float>) -> simd_quatf { simd_quatf(angle: Float(degrees * .pi / 180), axis: axis) }
        ball.simdOrientation = turn(pitch, [1, 0, 0]) * turn(rotation.z, [0, 0, 1]) * turn(rotation.y, [0, 1, 0]) * turn(rotation.x, [1, 0, 0])
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: diameter, height: diameter), antialiasingMode: .none)
        guard image.size.width > 0 else { return nil }
        if cache.count > 600 { cache.removeAll(keepingCapacity: true) }
        cache[key] = image
        return image
    }
}
