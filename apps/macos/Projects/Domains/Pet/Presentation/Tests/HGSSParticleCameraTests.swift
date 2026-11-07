import Foundation
import Testing
@testable import PetPresentation

struct HGSSParticleCameraTests {
    typealias Camera = HGSSParticleCamera
    typealias Vector = HGSSParticleSimulation.Vector

    @Test func neutralCameraPreservesExistingProjectionExactly() {
        let original = HGSSParticleProjection()
        let explicit = HGSSParticleProjection(camera: .neutral)
        for point in [Vector(), .init(x: 4096, y: 4096), .init(x: -12288, y: -2048, z: -5248)] {
            #expect(original.project(point) == explicit.project(point))
        }
        #expect(explicit.pixelsPerWorldUnit() == 48)
        #expect(explicit.billboardSize(baseScale: 1, aspectRatio: 4096) == CGSize(width: 96, height: 96))
    }

    @Test func originalAngleCalculationUsesQuantizedFixedPointAndDoesNotRollForZ() {
        var state = Camera.State.neutral
        state.setAngles([8192, 8192, 0])
        #expect(state.position == .init(x: 8190, y: -11584, z: 8190))
        state.setAngles([0, 0, 16384])
        #expect(state.position == .init(z: 16384))
        #expect(HGSSParticleProjection(camera: state).project(.init(x: 4096)) == CGPoint(x: 304, y: 192))
    }

    @Test func sourcePresetSelectorsAndDirectArgumentsPreserveProjectionTypeRules() {
        let presets: [(Int, [Int])] = [(1, [8192, 8192, 0]), (3, [53248, 8192, 4096]),
            (4, [9248, 3744, 0]), (5, [49664, 5952, 4096]), (6, [0, 0, 59536])]
        for (selector, angles) in presets {
            let result = Camera.configuration(selector: selector, actorIsPlayer: true)
            #expect(result.state.angles == angles)
            #expect(result.state.projectionType == 1)
            #expect(result.diagnostics.isEmpty)
        }
        let initial = Camera.configuration(selector: 1, actorIsPlayer: true).state
        let direct = Camera.configuration(selector: 2, arguments: [99, 0, 0, 32768], actorIsPlayer: true, previous: initial)
        #expect(direct.state.angles == [0, 0, 32768])
        #expect(direct.state.projectionType == 1)
        let reset = Camera.configuration(selector: 0, actorIsPlayer: true, previous: direct.state)
        #expect(reset.state.position == .init(z: 16384))
        #expect(reset.state.projectionType == 1)
    }

    @Test func cameraTargetSelectorsDoNotRecalculatePositionOrDistance() {
        let target = Vector(x: 4096, y: 2048)
        let result = Camera.configuration(selector: 7, actorIsPlayer: true, actorLookAt: target)
        #expect(result.state.target == target)
        #expect(result.state.position == .init(z: 16384))
        #expect(result.state.distance == 16384)
        #expect(result.diagnostics.isEmpty)
        let point = HGSSParticleProjection(camera: result.state).project(target)
        #expect(abs((point?.x ?? 0) - 256) < 0.02)
        #expect(abs((point?.y ?? 0) - 192) < 0.02)
    }

    @Test func invertedCameraUpMirrorsViewWhileInitializerKeepsOriginalOwnership() {
        let inverted = Camera.initializer(mode: 2, actorIsPlayer: true).state
        #expect(inverted.up == .init(y: -4096))
        #expect(HGSSParticleProjection(camera: inverted).project(.init(x: 4096, y: 4096)) == CGPoint(x: 208, y: 240))
        let normal = Camera.initializer(mode: 2, actorIsPlayer: false).state
        #expect(normal.up == .init(y: 4096))
        let projection = HGSSParticleProjection()
        let actor = Vector(x: -8000), target = Vector(x: 9000)
        #expect(projection.initialPlacement(mode: 2, actor: actor, target: target,
            actorIsPlayer: true, basePosition: .init())?.origin == target)
    }

    @Test func tiltedBillboardsRemainCameraFacingAndViewSpaceBaseStaysOutsideLookAtTransform() throws {
        let camera = Camera.configuration(selector: 1, actorIsPlayer: true).state
        let projection = HGSSParticleProjection(camera: camera)
        let corners = try #require(projection.quad(position: .init(), baseScale: 1, aspectRatio: 4096))
        #expect(abs(corners[1].x - corners[0].x - 96) < 0.001)
        #expect(abs(corners[2].y - corners[1].y - 96) < 0.001)
        #expect(corners[0].y == corners[1].y && corners[1].x == corners[2].x)
        let base = Vector(x: 4096)
        let viewSpace = try #require(projection.quad(position: base, baseScale: 1, aspectRatio: 4096,
            useViewSpace: true, emitterBasePosition: base))
        let worldSpace = try #require(projection.quad(position: base, baseScale: 1, aspectRatio: 4096))
        #expect(abs(viewSpace[0].x - worldSpace[0].x) > 10)
        #expect(abs(viewSpace[0].y - worldSpace[0].y) > 10)
        // Source child polygons concatenate rotation before scale, unlike their parents.
        let neutral = HGSSParticleProjection()
        let parent = try #require(neutral.quad(position: .init(), baseScale: 1, aspectRatio: 8192,
            rotation: 16384, drawType: 2))
        let child = try #require(neutral.quad(position: .init(), baseScale: 1, aspectRatio: 8192,
            rotation: 16384, drawType: 2, isChild: true))
        #expect(parent[0].y == 96 && child[0].y == 128)
    }

    @Test func tiltedProjectionCanUnprojectWorldPlaneAndReportsMalformedCameraInput() throws {
        let camera = Camera.configuration(selector: 1, actorIsPlayer: true).state
        let projection = HGSSParticleProjection(camera: camera)
        let world = try #require(projection.unprojectOnPlane(screen: CGPoint(x: 300, y: 160)))
        let restored = try #require(projection.project(world))
        #expect(abs(restored.x - 300) < 0.1)
        #expect(abs(restored.y - 160) < 0.1)
        #expect(!Camera.configuration(selector: 2, arguments: [0], actorIsPlayer: true).diagnostics.isEmpty)
        #expect(!Camera.configuration(selector: 99, actorIsPlayer: true).diagnostics.isEmpty)
        let missingLookAt = Camera.configuration(selector: 8, actorIsPlayer: true)
        #expect(missingLookAt.diagnostics.contains { $0.contains("variant10") })
    }
}
