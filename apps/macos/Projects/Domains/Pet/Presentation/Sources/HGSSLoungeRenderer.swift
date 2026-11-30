import AppKit
import SceneKit

/// Draws one Lounge frame at the DS's 256×192 with the HGSS field camera, following the player.
@MainActor
final class HGSSLoungeRenderer {
    static let screen = CGSize(width: 256, height: 192)

    private let bundle: Bundle
    let layout: LoungeLayout
    private let renderer: SCNRenderer
    private let cameraNode = SCNNode()
    private var scenes: [LoungeFloor: SCNScene] = [:]
    private var images: [String: NSImage] = [:]
    private let player = SCNNode()
    private lazy var exitArrow = makeExitArrow()
    private var playerFloor: LoungeFloor?

    init?(bundle: Bundle) {
        guard let layout = LoungeLayout.load(bundle: bundle), let device = MTLCreateSystemDefaultDevice() else { return nil }
        self.bundle = bundle
        self.layout = layout
        renderer = SCNRenderer(device: device, options: nil)
        cameraNode.camera = SCNCamera()
    }

    private func scene(_ floor: LoungeFloor) -> SCNScene? {
        if let scene = scenes[floor] { return scene }
        guard let mesh = HGSSLoungeFloorMesh.load(floor.rawValue, bundle: bundle) else { return nil }
        let scene = SCNScene()
        scene.background.contents = NSColor.black
        scene.rootNode.addChildNode(mesh.node(bundle: bundle, images: &images))
        for spot in LoungeSpot.all where spot.floor == floor {
            guard let sheet = spot.sheet else { continue }
            let staff = SCNNode(geometry: Self.card(floor.camera))
            show(sheet, row: spot.staffFacing.rawValue, column: 0, on: staff, camera: floor.camera)
            staff.simdPosition = Self.feet(x: Float(spot.target.x), z: Float(spot.target.z) + Self.spriteSouth,
                                           y: layout.height(floor, spot.target))
            scene.rootNode.addChildNode(staff)
        }
        scenes[floor] = scene
        return scene
    }

    /// The frame for this walker state; nil when the converted artwork is missing.
    func render(_ walker: LoungeWalker, sheet: String) -> NSImage? {
        guard let scene = scene(walker.place.floor) else { return nil }
        if player.parent !== scene.rootNode { player.removeFromParentNode(); scene.rootNode.addChildNode(player) }
        if cameraNode.parent !== scene.rootNode { cameraNode.removeFromParentNode(); scene.rootNode.addChildNode(cameraNode) }
        if exitArrow.parent !== scene.rootNode { exitArrow.removeFromParentNode(); scene.rootNode.addChildNode(exitArrow) }
        let arrow = walker.exitArrow(layout: layout)
        exitArrow.isHidden = arrow == nil
        if let arrow {
            // h_exit's quad lies 2 above the player's ground; the nudge phase moves it 2 further south.
            exitArrow.simdPosition = Self.feet(x: Float(arrow.tile.x), z: Float(arrow.tile.z) + (arrow.nudged ? 2.0 / 16 : 0),
                                              y: layout.height(walker.place.floor, walker.place.tile) + 2)
        }
        let camera = walker.place.floor.camera
        if playerFloor != walker.place.floor {
            playerFloor = walker.place.floor
            player.geometry = Self.card(camera)
            if let lens = cameraNode.camera { camera.apply(to: lens) }
        }
        let (x, z) = walker.position
        let feet = Self.feet(x: x, z: z, y: walker.height(layout: layout))
        player.simdPosition = Self.feet(x: x, z: z + Self.spriteSouth, y: feet.y)
        show(sheet, row: walker.place.facing.rawValue, column: walker.frameColumn, on: player, camera: camera)
        cameraNode.simdPosition = camera.position(target: feet)
        cameraNode.simdLook(at: feet, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        return renderer.snapshot(atTime: 0, with: Self.screen, antialiasingMode: .none)
    }

    /// The tile under a point of the 256×192 frame, for this walker state: the topmost tile whose projected
    /// square contains it, checked at each tile's own floor height.
    func tile(at point: CGPoint, walker: LoungeWalker) -> LoungeTile? {
        guard let rows = layout.floors[walker.place.floor.rawValue]?.rows else { return nil }
        let camera = walker.place.floor.camera
        let target = Self.feet(x: walker.position.x, z: walker.position.z, y: walker.height(layout: layout))
        func screen(_ x: Float, _ z: Float, _ y: Float) -> (point: CGPoint, scale: CGFloat) {
            camera.project(SIMD3(x * 16, y, z * 16), target: target, screen: Self.screen)
        }
        for spot in LoungeSpot.all where spot.floor == walker.place.floor && spot.sheet != nil {
            // A staff card covers its 32×32 sprite above the feet, scaled by its depth in perspective.
            let (feet, scale) = screen(Float(spot.target.x) + 0.5, Float(spot.target.z) + 0.5 + Self.spriteSouth,
                                       layout.height(spot.floor, spot.target))
            let side = 32 * scale
            if CGRect(x: feet.x - side / 2, y: feet.y - side, width: side, height: side).contains(point) { return spot.target }
        }
        var best: LoungeTile?
        for z in rows.indices.reversed() {
            for x in 0..<rows[z].count {
                let tile = LoungeTile(x: x, z: z)
                let isTarget = LoungeSpot.all.contains { $0.floor == walker.place.floor && $0.target == tile }
                guard isTarget || layout.isFloor(walker.place.floor, tile) || layout.isStairs(walker.place.floor, tile) else { continue }
                let y = layout.height(walker.place.floor, tile)
                // In perspective a tile projects to a trapezoid, so test the four projected corners.
                let quad = CGMutablePath()
                quad.addLines(between: [(0, 0), (1, 0), (1, 1), (0, 1)].map { screen(Float(x + $0.0), Float(z + $0.1), y).point })
                quad.closeSubpath()
                if quad.contains(point) { best = tile; break }
            }
            if best != nil { break }
        }
        return best
    }

    /// The doormat arrow: h_exit (field effect 0x55) is one flat 16×16 quad, unlit, pointing south.
    private func makeExitArrow() -> SCNNode {
        let plane = SCNPlane(width: 16, height: 16)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = HGSSLoungeArtwork.image("lounge-exit-arrow.png", bundle: bundle)
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.minificationFilter = .nearest
        material.diffuse.mipFilter = .none
        material.blendMode = .alpha
        material.shaderModifiers = [.fragment: "if (_output.color.a < 0.5) { discard_fragment(); }"]
        plane.firstMaterial = material
        let node = SCNNode(geometry: plane)
        // Flat on the ground with the image's top to the north, so the arrow's point faces south.
        node.eulerAngles.x = -.pi / 2
        return node
    }

    /// Field sprites are drawn 6 units south of their position, in tiles (ov5_021EDEB4; HGSS adds 6 << 12 to z after
    /// ov01_021F93AC). The camera keeps following the position itself.
    private static let spriteSouth: Float = 6.0 / 16

    private static func feet(x: Float, z: Float, y: Float) -> SIMD3<Float> {
        SIMD3(x * 16 + 8, y, z * 16 + 8)
    }

    private static func card(_ camera: HGSSLoungeCamera) -> SCNGeometry {
        let plane = SCNPlane(width: 32, height: camera.actorHeight)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.minificationFilter = .nearest
        material.diffuse.mipFilter = .none
        material.blendMode = .alpha
        material.shaderModifiers = [.fragment: "if (_output.color.a < 0.5) { discard_fragment(); }"]
        plane.firstMaterial = material
        return plane
    }

    /// Points a card at one 32×32 cell of a 4-column actor sheet, standing on its bottom edge.
    private func show(_ sheet: String, row: Int, column: Int, on node: SCNNode, camera: HGSSLoungeCamera) {
        guard let material = node.geometry?.firstMaterial else { return }
        if images[sheet] == nil { images[sheet] = HGSSLoungeArtwork.image(sheet, bundle: bundle) }
        guard let image = images[sheet] else { return }
        if material.diffuse.contents as? NSImage !== image { material.diffuse.contents = image }
        let rows = Float(image.size.height / 32)
        material.diffuse.contentsTransform = SCNMatrix4Mult(SCNMatrix4MakeScale(0.25, CGFloat(1 / rows), 1),
            SCNMatrix4MakeTranslation(CGFloat(column) * 0.25, CGFloat(Float(row) / rows), 0))
        node.pivot = SCNMatrix4MakeTranslation(0, -camera.actorHeight / 2, 0)
    }
}
