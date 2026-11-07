import Foundation
import Testing
@testable import PetPresentation

struct HGSSParticleProjectionTests {
    private let projection = HGSSParticleProjection()

    @Test func sourceBattlerAnchorsAreAbsoluteAcrossProjectionModes() throws {
        let player = try #require(projection.variantPosition(role: 0, variant: 0))
        let opponent = try #require(projection.variantPosition(role: 1, variant: 0))
        #expect(player == .init(x: -9616, y: -5464, z: 64))
        #expect(opponent == .init(x: 11056, y: 4400, z: -5248))
        #expect(projection.variantPosition(role: 0, variant: 1) == .init(x: -3968, y: -3328, z: 64))
        let playerPixel = try #require(projection.project(player))
        let opponentPixel = try #require(projection.project(opponent))
        #expect(abs(playerPixel.x - 142.87058823529412) < 0.000001)
        #expect(abs(playerPixel.y - 256.28235294117644) < 0.000001)
        #expect(abs(opponentPixel.x - 354.1301775147929) < 0.000001)
        #expect(abs(opponentPixel.y - 152.94674556213016) < 0.000001)
        let orthographic = HGSSParticleProjection(perspective: false)
        #expect(orthographic.variantPosition(role: 0, variant: 0) == .init(x: -10240, y: -6400, z: 64))
        #expect(orthographic.variantPosition(role: 1, variant: 0) == .init(x: 10240, y: 3072, z: -5248))
        #expect(projection.variantPosition(role: 6, variant: 0) == nil)
        #expect(projection.variantPosition(role: 0, variant: 12) == nil)
    }

    @Test func originalCameraOriginAndWorldPixelScale() throws {
        let origin = try #require(projection.project(.init()))
        #expect(origin == CGPoint(x: 256, y: 192))
        let unit = try #require(projection.project(.init(x: 4096, y: 4096)))
        #expect(unit == CGPoint(x: 304, y: 144))
        #expect(projection.pixelsPerWorldUnit() == 48)
    }

    @Test func fullScreenCameraIsNotRecentredInClippedBattlefield() throws {
        let center = try #require(projection.project(.init()))
        #expect(center.y == 192)
        #expect(center.y != HGSSBattleLayout.stage.height / 2)
    }

    @Test func depthUsesPerspectiveAndOriginalClippingPlanes() throws {
        let front = try #require(projection.project(.init(x: 4096, z: 8192)))
        let back = try #require(projection.project(.init(x: 4096, z: -8192)))
        #expect(front.x == 352)
        #expect(back.x == 288)
        #expect(projection.project(.init(z: 16384)) == nil)
        #expect(projection.project(.init(z: 14336)) == nil)
        #expect(projection.project(.init(z: -4096000)) == nil)
        #expect(projection.project(.init(x: .infinity)) == nil)
    }

    @Test func originalOrthographicModeRetainsDepthIndependentSize() throws {
        let orthographic = HGSSParticleProjection(perspective: false)
        #expect(orthographic.project(.init(x: 4096, z: 8192))?.x == 304)
        #expect(orthographic.project(.init(x: 4096, z: -8192))?.x == 304)
    }

    @Test func sceneAnchorRoundTripAtParticleDepth() {
        for point in [HGSSBattleLayout.playerTarget, HGSSBattleLayout.opponentTarget, CGPoint(x: 214, y: 186)] {
            for z in [-5248.0, 0, 64] {
                let world = projection.unproject(screen: point, z: z)
                let restored = projection.project(world)
                #expect(abs((restored?.x ?? 0) - point.x) < 0.00001)
                #expect(abs((restored?.y ?? 0) - point.y) < 0.00001)
            }
        }
    }

    @Test func originalQuadExtentAspectScaleDirectionAndRotation() throws {
        let square = try #require(projection.billboardSize(baseScale: 1, aspectRatio: 4096))
        #expect(square == CGSize(width: 96, height: 96))
        let horizontal = try #require(projection.billboardSize(baseScale: 1, aspectRatio: 8192,
            animationScale: 0.5, scaleDirection: 1))
        #expect(horizontal == CGSize(width: 96, height: 96))
        let vertical = try #require(projection.billboardSize(baseScale: 1, aspectRatio: 8192,
            animationScale: 0.5, scaleDirection: 2))
        #expect(vertical == CGSize(width: 192, height: 48))
        let corners = try #require(projection.billboardCorners(position: .init(), baseScale: 1,
            aspectRatio: 4096, rotation: 16384))
        #expect(abs(corners[0].x - 208) < 0.00001)
        #expect(abs(corners[0].y - 240) < 0.00001)
    }
    @Test func directionalBillboardUsesVelocityAndSourceDbbScale() throws {
        let vertical = try #require(projection.quad(position: .init(), velocity: .init(y: 4096),
            baseScale: 1, aspectRatio: 4096, drawType: 1, dbbScale: 4096))
        #expect(vertical[0] == CGPoint(x: 208, y: 96))
        #expect(vertical[2] == CGPoint(x: 304, y: 288))
        let horizontal = try #require(projection.quad(position: .init(), velocity: .init(x: 4096),
            baseScale: 1, aspectRatio: 4096, drawType: 1, dbbScale: 4096))
        #expect(horizontal[0] == CGPoint(x: 352, y: 144))
        #expect(horizontal[2] == CGPoint(x: 160, y: 240))
        // Original code drops billboards with velocity parallel to camera look.
        #expect(projection.quad(position: .init(), velocity: .init(z: 4096),
            baseScale: 1, aspectRatio: 4096, drawType: 1) == nil)
    }

    @Test func polygonRotationUsesOriginalThreeDimensionalPlanes() throws {
        let flat = try #require(projection.quad(position: .init(), baseScale: 1,
            aspectRatio: 4096, drawType: 2))
        #expect(flat[0] == CGPoint(x: 208, y: 144))
        let rotated = try #require(projection.quad(position: .init(), baseScale: 1,
            aspectRatio: 4096, rotation: 16384, drawType: 2))
        // A Y-rotated XY quad is viewed edge-on, with perspective depth retained.
        #expect(abs(rotated[0].x - 256) < 0.00001)
        #expect(abs(rotated[0].y - 128) < 0.00001)
        #expect(abs(rotated[1].y - 153.6) < 0.00001)
        let ground = try #require(projection.quad(position: .init(), baseScale: 1,
            aspectRatio: 4096, drawType: 2, referencePlane: 1))
        #expect(ground.allSatisfy { $0.y == 192 })
        #expect(ground[0].x == 192)
        #expect(abs(ground[2].x - 294.4) < 0.00001)
    }

    @Test func directionalPolygonFacesVelocityOrEmitterWithoutNaN() throws {
        let forward = try #require(projection.quad(position: .init(), velocity: .init(y: 4096),
            baseScale: 1, aspectRatio: 4096, drawType: 3))
        #expect(forward.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        let facing = try #require(projection.quad(position: .init(), velocity: .init(),
            baseScale: 1, aspectRatio: 4096, drawType: 3,
            faceEmitter: true, localPosition: .init(x: 4096)))
        #expect(facing.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(projection.quad(position: .init(), velocity: .init(),
            baseScale: 1, aspectRatio: 4096, drawType: 3) == nil)
    }

    @Test func singleBattlePlacementModesFollowOriginalOwners() throws {
        let actor = HGSSParticleSimulation.Vector(x: 1000, y: 2000)
        let target = HGSSParticleSimulation.Vector(x: 9000, y: 7000)
        let base = HGSSParticleSimulation.Vector(x: 100, y: 200)
        for mode in [3, 19, 21] {
            let p = try #require(projection.initialPlacement(mode: mode, actor: actor,
                target: target, actorIsPlayer: true, basePosition: base))
            #expect(p.origin == actor + base)
        }
        for mode in [4, 20] {
            let p = try #require(projection.initialPlacement(mode: mode, actor: actor,
                target: target, actorIsPlayer: true, basePosition: base))
            #expect(p.origin == target + base)
        }
        for mode in [0, 18, 22] {
            #expect(projection.initialPlacement(mode: mode, actor: actor,
                target: target, actorIsPlayer: false, basePosition: base)?.origin == base)
        }
        #expect(projection.initialPlacement(mode: 2, actor: actor,
            target: target, actorIsPlayer: false, basePosition: base)?.origin == target + base)
        #expect(projection.initialPlacement(mode: 17, actor: actor,
            target: target, actorIsPlayer: true, basePosition: base) == nil)
    }

    @Test func inlinePlacementMirrorsAxisAndRetargetsActualBehavior() throws {
        let actor = HGSSParticleSimulation.Vector(x: 1000, y: 2000)
        let target = HGSSParticleSimulation.Vector(x: 9000, y: 7000)
        let base = HGSSParticleSimulation.Vector(x: 100, y: 200)
        var blocks = Array(repeating: [0, 0, 0], count: 8)
        blocks[0] = [4096, 512, 0]
        let convergence = try #require(projection.initialPlacement(mode: 9,
            actor: actor, target: target, actorIsPlayer: true, basePosition: base, blocks: blocks))
        #expect(convergence.origin == actor + base)
        #expect(convergence.axis == .init(x: 4096, y: 512))
        #expect(convergence.behaviorKind == 29)
        #expect(convergence.behaviorTarget == actor - target)
        let mirrored = try #require(projection.initialPlacement(mode: 5,
            actor: actor, target: target, actorIsPlayer: false, basePosition: base, blocks: blocks))
        #expect(mirrored.axis == .init(x: -4096, y: -512))
        let swapped = try #require(projection.initialPlacement(mode: 6,
            actor: actor, target: target, actorIsPlayer: true, basePosition: base, blocks: blocks))
        #expect(swapped.origin == target + base)
        #expect(swapped.axis == .init(x: -4096, y: -512))
        blocks[7] = [4096, -4096, 512]
        blocks.append([1024, 2048, 3072, 4])
        let masked = try #require(projection.initialPlacement(mode: 16,
            actor: actor, target: target, actorIsPlayer: false, basePosition: base, blocks: blocks))
        #expect(masked.origin == .init(x: -3996, y: 4296))
        #expect(masked.behaviorKind == 26)
        #expect(masked.behaviorTarget == .init(x: -3072, y: 6144, z: -3072))
    }

    @Test func solarBeamDirectionalMatrixKeepsSourceScaleAndVerticalAxis() throws {
        // SPA107 emitter10: baseScale13643, animation1827, axis+Y.
        // FX_MUL(13643,1827)=6085. A vertical beam is intentional source data.
        let points = try #require(projection.quad(position: .init(), velocity: .init(y: 76),
            baseScale: 13643.0 / 4096, aspectRatio: 4096,
            animationScale: 1827.0 / 4096, drawType: 1))
        #expect(points[0] == CGPoint(x: 184.69140625, y: 120.69140625))
        #expect(points[2] == CGPoint(x: 327.30859375, y: 263.30859375))
    }

    @Test func billboardMatrixRoundsEachSourceProductBeforeVertices() throws {
        // Same source scale rotated45 degrees: each matrix coefficient4302.
        // The previous floating matrix differed even though all inputs werefx12.
        let points = try #require(projection.quad(position: .init(),
            baseScale: 13643.0 / 4096, aspectRatio: 4096,
            animationScale: 1827.0 / 4096, rotation: 8192))
        #expect(points[0] == CGPoint(x: 155.171875, y: 192))
        #expect(points[2] == CGPoint(x: 356.828125, y: 192))
    }

}
