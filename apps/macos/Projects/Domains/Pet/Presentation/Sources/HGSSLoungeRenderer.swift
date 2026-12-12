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
    /// Actor sheets read for clicks, by name.
    private var pixels: [String: NSBitmapImageRep] = [:]
    private let player = SCNNode()
    private lazy var exitArrow = makeExitArrow()
    /// One kage quad shared by every field object's shadow, so the time of day changes them all at once.
    private lazy var shadow = makeShadow()
    private lazy var playerShadow = shadowNode()
    private var playerFloor: LoungeFloor?
    private var guides: [LoungeGuide: SCNNode] = [:]
    private var guideShadows: [LoungeGuide: SCNNode] = [:]
    /// The link counters' gate (c_pc04_op) and back door (p_door_op) nodes, keyed as `layout.doors`.
    private var gates: [String: SCNNode] = [:]
    private var doors: [String: SCNNode] = [:]
    /// The nurse's card, posed by the heal; the six balls on machine_pc02 and the monitor's material (lounge-heal.json).
    private var nurse: (node: SCNNode, sheet: String)?
    private lazy var heal = HGSSLoungeHeal.load(bundle: bundle)
    private var healBalls: [SCNNode] = []
    private var monitors: [SCNMaterial] = []
    private var pcScreens: [SCNMaterial] = []
    /// machine_pc03's screen stands about 23 units from the heal's anchor; the PC's about 60.
    private static let healScreenReach: CGFloat = 40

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
            if spot.service == .heal { nurse = (staff, sheet) }
            let shade = shadowNode()
            shade.simdPosition = Self.shadowSpot(x: Float(spot.target.x), z: Float(spot.target.z), y: layout.height(floor, spot.target))
            scene.rootNode.addChildNode(shade)
        }
        if let gate = HGSSLoungeFloorMesh.load("gate", bundle: bundle), let door = HGSSLoungeFloorMesh.load("door", bundle: bundle) {
            for (name, origin) in layout.doors where origin.gate.count == 3 && origin.door.count == 3 {
                let gateNode = gate.node(bundle: bundle, images: &images)
                gateNode.simdPosition = SIMD3(origin.gate[0], origin.gate[1], origin.gate[2])
                gates[name] = gateNode
                scene.rootNode.addChildNode(gateNode)
                let doorNode = door.node(bundle: bundle, images: &images)
                doorNode.simdPosition = SIMD3(origin.door[0], origin.door[1], origin.door[2])
                doors[name] = doorNode
                scene.rootNode.addChildNode(doorNode)
            }
        }
        if let heal, let ball = HGSSLoungeFloorMesh.load("heal-ball", bundle: bundle) {
            // pc_moni dresses two screens: machine_pc03's on the wall behind the nurse, and the PC's beside the counter.
            // Only the heal machine's follows the heal; the PC's lights when it is used.
            let screens = scene.rootNode.childNodes { node, _ in node.geometry?.firstMaterial?.name == heal.monitor.material }
            for screen in screens {
                guard let material = screen.geometry?.firstMaterial else { continue }
                let (low, high) = screen.boundingBox
                let x = (low.x + high.x) / 2 - CGFloat(heal.anchor[0]), z = (low.z + high.z) / 2 - CGFloat(heal.anchor[2])
                if (x * x + z * z).squareRoot() < Self.healScreenReach { monitors.append(material) } else { pcScreens.append(material) }
            }
            healBalls = heal.offsets.map { offset in
                let node = ball.node(bundle: bundle, images: &images)
                node.simdPosition = SIMD3(heal.anchor[0] + offset[0], heal.anchor[1] + offset[1], heal.anchor[2] + offset[2])
                node.isHidden = true
                scene.rootNode.addChildNode(node)
                return node
            }
        }
        for guide in LoungeGuide.allCases {
            let node = SCNNode(geometry: Self.card(floor.camera))
            guides[guide] = node
            scene.rootNode.addChildNode(node)
            let shade = shadowNode()
            guideShadows[guide] = shade
            scene.rootNode.addChildNode(shade)
        }
        scenes[floor] = scene
        return scene
    }

    /// The frame for this walker state; nil when the converted artwork is missing. `healCharge` sets the idle heal
    /// machine's screen (`LoungeHealing.idleMonitorPicture`); `pcOn` lights the PC's screen while the player turns it on.
    func render(_ walker: LoungeWalker, sheet: String, healCharge: Double = 0, pcOn: Bool = false) -> NSImage? {
        guard let scene = scene(walker.place.floor) else { return nil }
        if player.parent !== scene.rootNode { player.removeFromParentNode(); scene.rootNode.addChildNode(player) }
        if cameraNode.parent !== scene.rootNode { cameraNode.removeFromParentNode(); scene.rootNode.addChildNode(cameraNode) }
        if exitArrow.parent !== scene.rootNode { exitArrow.removeFromParentNode(); scene.rootNode.addChildNode(exitArrow) }
        if playerShadow.parent !== scene.rootNode { playerShadow.removeFromParentNode(); scene.rootNode.addChildNode(playerShadow) }
        let look = Self.shadowLook
        if let plane = shadow as? SCNPlane, plane.width != 16 * look.x || plane.height != 16 * look.z {
            plane.width = 16 * look.x
            plane.height = 16 * look.z
        }
        shadow.firstMaterial?.transparency = look.alpha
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
        // Only this visit's guests show; the other guides' cards wait hidden.
        let visiting = Set(walker.guides.filter { $0.floor == walker.place.floor }.map(\.guide))
        for (guide, node) in guides { node.isHidden = !visiting.contains(guide) }
        for (guide, shade) in guideShadows { shade.isHidden = !visiting.contains(guide) }
        for guide in walker.guides where guide.floor == walker.place.floor {
            guard let node = guides[guide.guide] else { continue }
            let (x, z) = guide.position
            node.simdPosition = Self.feet(x: x, z: z + Self.spriteSouth, y: layout.height(guide.floor, guide.tile))
            guideShadows[guide.guide]?.simdPosition = Self.shadowSpot(x: x, z: z, y: layout.height(guide.floor, guide.tile))
            show(guide.sheet, row: guide.facing.rawValue, column: guide.frameColumn, on: node, camera: camera)
        }
        poseDoors(walker)
        poseHeal(walker, camera: camera, charge: healCharge)
        posePC(on: pcOn)
        player.isHidden = !walker.isPlayerVisible
        playerShadow.isHidden = player.isHidden
        let (x, z) = walker.position
        let feet = Self.feet(x: x, z: z, y: walker.height(layout: layout))
        player.simdPosition = Self.feet(x: x, z: z + Self.spriteSouth, y: feet.y)
        playerShadow.simdPosition = Self.shadowSpot(x: x, z: z, y: feet.y)
        if let picture = walker.healing?.playerPicture {
            show(sheet + "-heal", row: picture / 4, column: picture % 4, on: player, camera: camera)
        } else {
            show(sheet, row: walker.frameRow, column: walker.frameColumn, on: player, camera: camera)
        }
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
        // A card stands its 32×32 sprite above the feet, scaled by its depth in perspective, and takes the clicks on the
        // pixels it draws: the empty rest of the cell would cover what stands behind it (the TV behind its watcher).
        let cards = LoungeSpot.all.filter { $0.floor == walker.place.floor && $0.sheet != nil }
            .map { (tile: $0.target, x: Float($0.target.x), z: Float($0.target.z), sheet: $0.sheet ?? "", row: $0.staffFacing.rawValue, column: 0) }
            + walker.guides.filter { $0.floor == walker.place.floor }
            .map { (tile: $0.tile, x: $0.position.x, z: $0.position.z, sheet: $0.sheet, row: $0.facing.rawValue, column: $0.frameColumn) }
        for card in cards {
            let (feet, scale) = screen(card.x + 0.5, card.z + 0.5 + Self.spriteSouth, layout.height(walker.place.floor, card.tile))
            let side = 32 * scale
            let x = Int(((point.x - (feet.x - side / 2)) / scale).rounded(.down))
            let y = Int(((point.y - (feet.y - side)) / scale).rounded(.down))
            if draws(card.sheet, row: card.row, column: card.column, x: x, y: y) { return card.tile }
        }
        var best: LoungeTile?
        for z in rows.indices.reversed() {
            for x in 0..<rows[z].count {
                let tile = LoungeTile(x: x, z: z)
                let isTarget = LoungeSpot.all.contains { $0.floor == walker.place.floor && $0.target == tile }
                    || walker.guides.contains { $0.floor == walker.place.floor && $0.tile == tile }
                guard isTarget || layout.isFloor(walker.place.floor, tile) else { continue }
                let y = layout.height(walker.place.floor, tile)
                // In perspective a tile projects to a trapezoid, so test the four projected corners.
                let quad = CGMutablePath()
                quad.addLines(between: [(0, 0), (1, 0), (1, 1), (0, 1)].map { screen(Float(x + $0.0), Float(z + $0.1), y).point })
                quad.closeSubpath()
                if quad.contains(point) { best = tile; break }
            }
            if best != nil { break }
        }
        // A PC, the TV or the vending machine also takes a click on its body: the front face of the tile, three
        // tiles (48) tall. Behind each there is only wall, and anything in front of
        // it, nearer the camera, keeps the click.
        for spot in LoungeSpot.all where spot.floor == walker.place.floor && spot.sheet == nil {
            guard best.map({ $0.z < spot.target.z }) ?? true else { continue }
            let x = Float(spot.target.x), z = Float(spot.target.z + 1), y = layout.height(walker.place.floor, spot.target)
            let face = CGMutablePath()
            face.addLines(between: [screen(x, z, y), screen(x + 1, z, y), screen(x + 1, z, y + 48), screen(x, z, y + 48)].map(\.point))
            face.closeSubpath()
            if face.contains(point) { return spot.target }
        }
        return best
    }

    /// The escorting counter's gate turns about its hinge toward the staff side (spec D4: +y turns the free end north)
    /// and its door slides east while narrowing (p_door_op: tx 0…9, sx 1…0.1); the other counter stays shut.
    private func poseDoors(_ walker: LoungeWalker) {
        let active: String? = switch walker.escort?.service {
        case .trade: "trade"
        case .battle: "battle"
        default: nil
        }
        for (name, gate) in gates {
            gate.eulerAngles.y = name == active ? CGFloat(walker.gateAngle * .pi / 180) : 0
        }
        for (name, door) in doors {
            guard let origin = layout.doors[name]?.door.first else { continue }
            let frame = name == active ? Float(walker.doorFrame) : 0
            door.simdPosition.x = origin + frame
            door.simdScale.x = 1 - frame / Float(LoungeEscort.doorFrames)
        }
    }

    /// The heal: the nurse's facing or bow, the balls on the tray and the balls' and monitor's pattern pictures. With no
    /// heal running the tray is empty, as in the original, and the screen shows the charge
    /// (docs/specs/2026-12-03-lounge-heal-machine-charge.md).
    private func poseHeal(_ walker: LoungeWalker, camera: HGSSLoungeCamera, charge: Double) {
        if let nurse {
            let picture = walker.healing?.nursePicture ?? LoungeFacing.down.rawValue * 4
            show(nurse.sheet, row: picture / 4, column: picture % 4, on: nurse.node, camera: camera)
        }
        guard let heal else { return }
        let shown = walker.healing?.ballsShown ?? 0
        let ball = image(heal.ball.textures[heal.ball.texture(at: walker.healing?.ballFrame ?? 0)])
        for (index, node) in healBalls.enumerated() {
            node.isHidden = index >= shown
            for child in node.childNodes where child.geometry?.firstMaterial?.diffuse.contents as? NSImage !== ball {
                child.geometry?.firstMaterial?.diffuse.contents = ball
            }
        }
        let picture = walker.healing.map { heal.monitor.texture(at: $0.monitorFrame ?? 0) } ?? LoungeHealing.idleMonitorPicture(charge)
        let screen = image(heal.monitor.textures[picture])
        for monitor in monitors where monitor.diffuse.contents as? NSImage !== screen { monitor.diffuse.contents = screen }
    }

    /// The PC's screen: off (pc_moni's first picture) until the player turns it on, then its brightest.
    private func posePC(on: Bool) {
        guard let heal else { return }
        let screen = image(heal.monitor.textures[on ? heal.monitor.textures.count - 1 : 0])
        for material in pcScreens where material.diffuse.contents as? NSImage !== screen { material.diffuse.contents = screen }
    }

    private func image(_ name: String) -> NSImage? {
        if images[name] == nil { images[name] = HGSSLoungeArtwork.image(name, bundle: bundle) }
        return images[name]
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

    /// A field object's shadow: renderer 0 (ov01_021FD41C) draws a/1/0/3 0x1F kage, a flat 16×16 quad, at the object's
    /// own position (not the sprite's) moved 0.5 west and 1 south (ov01_021FD7D4). Every Lounge sprite asks for it
    /// (shadow type 1 in ov01_02206D00), indoors too. Unlit, depth tested but not written, drawn after the sprites.
    private func makeShadow() -> SCNGeometry {
        let plane = SCNPlane(width: 16, height: 16)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = HGSSLoungeArtwork.image("lounge-field-shadow.png", bundle: bundle)
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.minificationFilter = .nearest
        material.diffuse.mipFilter = .none
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.shaderModifiers = [.fragment: "if (_output.color.a < 0.01) { discard_fragment(); }"]
        plane.firstMaterial = material
        return plane
    }

    private func shadowNode() -> SCNNode {
        let node = SCNNode(geometry: shadow)
        node.eulerAngles.x = -.pi / 2
        node.renderingOrder = 2
        return node
    }

    /// Follows the sprite, which stands 6 south of the object: from the object's own position the ellipse would sit
    /// wholly behind the body here, where HGSS shows it under the feet. Just above the ground, where the DS puts it 3 below.
    private static func shadowSpot(x: Float, z: Float, y: Float) -> SIMD3<Float> {
        feet(x: x, z: z + spriteSouth, y: y + 1.0 / 16) + SIMD3(-0.5, 0, 1)
    }

    /// The shadow's alpha and x/z scale: the original's daytime look, ov01_02208EB4 (alpha 18 of 31) and ov01_02208F38
    /// (1.25, 1.25). HGSS follows the time of day (ov01_021FD4F4) indoors too; the Lounge's facilities are indoors, so it
    /// keeps the day's shadow at any hour (owner's call, 2026-12-01). The alpha is half the original's, so it only hints
    /// at a shadow on the light floor (owner's call, 2026-11-30).
    static let shadowLook: (alpha: CGFloat, x: CGFloat, z: CGFloat) = (18 / 31 / 2, 1.25, 1.25)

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

    /// Whether one 32×32 cell of a 4-column actor sheet draws a pixel at (x, y), counted from the cell's top left.
    private func draws(_ sheet: String, row: Int, column: Int, x: Int, y: Int) -> Bool {
        guard (0..<32).contains(x), (0..<32).contains(y) else { return false }
        if pixels[sheet] == nil, let data = HGSSLoungeArtwork.image(sheet, bundle: bundle)?.tiffRepresentation {
            pixels[sheet] = NSBitmapImageRep(data: data)
        }
        guard let bitmap = pixels[sheet] else { return false }
        let k = max(1, bitmap.pixelsWide / 128)
        return (bitmap.colorAt(x: (column * 32 + x) * k, y: (row * 32 + y) * k)?.alphaComponent ?? 0) > 0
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
