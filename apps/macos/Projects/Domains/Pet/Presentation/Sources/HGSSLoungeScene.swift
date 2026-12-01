import AppKit
import SceneKit

/// One Lounge floor converted from the HGSS land models and props (scripts/convert-hgss-lounge-scenes.py).
struct HGSSLoungeFloorMesh: Decodable {
    struct Material: Decodable {
        let texture: String?
        let repeatS, repeatT, mirrorS, mirrorT: Bool
        let alpha: Int
        let showsBack, showsFront: Bool
    }

    struct Mesh: Decodable {
        let material: Int
        let positions: [Float]
        let uvs: [Float]
        let colors: [Float]
    }

    let floor: String
    let materials: [Material]
    let meshes: [Mesh]

    static func load(_ floor: String, bundle: Bundle) -> HGSSLoungeFloorMesh? {
        guard let url = HGSSLoungeArtwork.url("lounge-\(floor)", "json", bundle: bundle),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    /// The floor's SceneKit node, in HGSS world units: tile (x, z) covers 16x…16x+16, 16z…16z+16.
    func node(bundle: Bundle, images: inout [String: NSImage]) -> SCNNode {
        let root = SCNNode()
        for mesh in meshes {
            let count = mesh.positions.count / 3
            let vertices = (0..<count).map { SCNVector3(mesh.positions[$0 * 3], mesh.positions[$0 * 3 + 1], mesh.positions[$0 * 3 + 2]) }
            let uvs = (0..<count).map { CGPoint(x: CGFloat(mesh.uvs[$0 * 2]), y: CGFloat(mesh.uvs[$0 * 2 + 1])) }
            let colors = Data(bytes: mesh.colors.flatMap { [$0] }, count: mesh.colors.count * MemoryLayout<Float>.size)
            let colorSource = SCNGeometrySource(data: colors, semantic: .color, vectorCount: count, usesFloatComponents: true,
                                                componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size,
                                                dataOffset: 0, dataStride: 3 * MemoryLayout<Float>.size)
            let element = SCNGeometryElement(indices: (0..<UInt32(count)).map { $0 }, primitiveType: .triangles)
            let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(textureCoordinates: uvs), colorSource],
                                       elements: [element])
            geometry.firstMaterial = material(materials[mesh.material], bundle: bundle, images: &images)
            root.addChildNode(SCNNode(geometry: geometry))
        }
        return root
    }

    private func material(_ source: Material, bundle: Bundle, images: inout [String: NSImage]) -> SCNMaterial {
        let material = SCNMaterial()
        // The texture file names it, so the heal can find machine_pc03's monitor.
        material.name = source.texture
        material.lightingModel = .constant
        if let name = source.texture {
            if images[name] == nil { images[name] = HGSSLoungeArtwork.image(name, bundle: bundle) }
            material.diffuse.contents = images[name]
        } else {
            material.diffuse.contents = NSColor.white
        }
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.minificationFilter = .nearest
        material.diffuse.mipFilter = .none
        material.diffuse.wrapS = source.mirrorS ? .mirror : source.repeatS ? .repeat : .clamp
        material.diffuse.wrapT = source.mirrorT ? .mirror : source.repeatT ? .repeat : .clamp
        material.transparency = CGFloat(source.alpha) / 31
        material.blendMode = .alpha
        material.isDoubleSided = source.showsBack && source.showsFront
        material.cullMode = source.showsFront ? .back : .front
        // DS alpha test: fully transparent texels draw nothing and write no depth.
        material.shaderModifiers = [.fragment: "if (_output.color.a < 0.004) { discard_fragment(); }"]
        return material
    }
}

enum HGSSLoungeArtwork {
    static func url(_ name: String, _ ext: String, bundle: Bundle) -> URL? {
        bundle.url(forResource: name, withExtension: ext, subdirectory: "HGSSLoungeArtwork/scenes")
            ?? bundle.url(forResource: name, withExtension: ext)
    }

    static func image(_ file: String, bundle: Bundle) -> NSImage? {
        let name = (file as NSString).deletingPathExtension
        return url(name, "png", bundle: bundle).flatMap(NSImage.init(contentsOf:))
    }
}

/// An HGSS field camera record (ov01_02206478[type]): distance, pitch, field of view and clip planes, kept as the
/// original integers. Type 4 (the Pokémon Center's) projects orthographically; other types, such as outdoor
/// towns' type 8, in perspective.
struct HGSSLoungeCamera: Equatable {
    let distance: Int32
    let angleX: UInt16
    let perspectiveAngle: UInt16
    let near: Float
    let far: Float
    let isOrthographic: Bool

    static let center = HGSSLoungeCamera(distance: 0x0061_B89B, angleX: 0xDC82, perspectiveAngle: 0x0281,
                                         near: Float(0x0009_6000) / 4096, far: Float(0x006C_7000) / 4096, isOrthographic: true)

    static func radians(_ index: UInt16) -> Float { Float(index) / 65536 * 2 * .pi }

    /// How far below the horizon the camera looks.
    var pitch: Float { Self.radians(0 &- angleX) }
    /// Camera_ApplyPerspectiveType: the angle is half the vertical field of view; orthographic half height = tan × distance.
    var halfHeight: Float { tan(Self.radians(perspectiveAngle)) * Float(distance) / 4096 }
    /// A vertical actor card this tall shows its 32 sprite pixels as 32 screen pixels at the target.
    var actorHeight: CGFloat { CGFloat(32 / cos(pitch)) }

    /// Camera_CalcLookAtPosFromTargetAndAngle with angle.y = 0.
    func position(target: SIMD3<Float>) -> SIMD3<Float> {
        let d = Float(distance) / 4096
        return target + SIMD3(0, sin(pitch) * d, cos(pitch) * d)
    }

    func apply(to camera: SCNCamera) {
        camera.usesOrthographicProjection = isOrthographic
        camera.orthographicScale = Double(halfHeight)
        camera.fieldOfView = CGFloat(2 * Self.radians(perspectiveAngle) * 180 / .pi)
        camera.projectionDirection = .vertical
        camera.zNear = Double(near)
        camera.zFar = Double(far)
    }

    /// Where a world point lands in a `screen`-sized frame looking at `target` (y grows downward), and how many
    /// screen pixels one world unit spans there.
    func project(_ point: SIMD3<Float>, target: SIMD3<Float>, screen: CGSize) -> (point: CGPoint, scale: CGFloat) {
        let v = point - position(target: target)
        let right = v.x, up = v.y * cos(pitch) - v.z * sin(pitch), depth = -v.y * sin(pitch) - v.z * cos(pitch)
        let half = Float(screen.height / 2)
        let perUnit = isOrthographic ? half / halfHeight : half / (max(depth, near) * tan(Self.radians(perspectiveAngle)))
        return (CGPoint(x: screen.width / 2 + CGFloat(right * perUnit), y: screen.height / 2 - CGFloat(up * perUnit)), CGFloat(perUnit))
    }
}
