import AppKit
import Foundation
import Testing
@testable import PetPresentation

private final class CallbackResources: NSObject {}

@MainActor
struct HGSSParticleCallbackTests {
    typealias Motion = HGSSParticleSimulation
    typealias Callback = HGSSParticleCallback

    private func emitter() throws -> HGSSOriginalMoveEffects.Emitter {
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: Bundle(for: CallbackResources.self)))
        let program = try #require(catalog.program(for: 53))
        return program.emitters[1]
    }
    private func state(_ emitter: HGSSOriginalMoveEffects.Emitter) -> Motion.EmitterState {
        .init(position: Motion.Vector(emitter.basePosition), axis: Motion.Vector(emitter.axis), particleVelocity: .init(),
            emitterVelocity: .init(), radius: Double(emitter.radius), length: Double(emitter.length),
            emissionCount: emitter.emissionCount, scale: emitter.scale, particleLife: emitter.particleLife)
    }

    @Test func flamethrowerUsesOriginalMouthVariantAndDirectionTable() throws {
        let emitter = try emitter()
        let mouth = Motion.Vector(x: -7000, y: -2500)
        let context = Callback.Context(actorWorld: .init(x: -8192, y: -4096), targetWorld: .init(x: 8192, y: 4096),
            actorIsPlayer: true, actorVariants: [1: mouth])
        let result = Callback.configure(emitter: emitter, blocks: [[0, 2, 6, 1, 0, 0]], context: context, state: state(emitter))
        #expect(result.state.position == mouth + Motion.Vector(emitter.basePosition))
        #expect(result.state.axis == .init(x: 3776, y: 2112, z: 1532))
        #expect(result.cameraSelector == 0 && result.diagnostics.isEmpty)
        let opponent = Callback.Context(actorWorld: context.targetWorld, targetWorld: context.actorWorld,
            actorIsPlayer: false, actorVariants: [1: mouth])
        let reverse = Callback.configure(emitter: emitter, blocks: [[0, 2, 6, 1, 0, 0]], context: opponent, state: state(emitter))
        #expect(reverse.state.axis == .init(x: -4228, y: -2728, z: 1532))
        let selfTarget = Callback.Context(actorWorld: context.actorWorld, targetWorld: context.actorWorld,
            actorIsPlayer: true, targetIsActor: true, actorVariants: [1: mouth])
        let howl = Callback.configure(emitter: emitter, blocks: [[0, 2, 6, 1, 0, 0]], context: selfTarget, state: state(emitter))
        #expect(howl.state.axis == .init())

    }

    @Test func directOffsetsAreSignedAndMirrorBothAxesWithoutFlippingDepth() throws {
        let emitter = try emitter()
        let context = Callback.Context(actorWorld: .init(), targetWorld: .init(), actorIsPlayer: false)
        let result = Callback.configure(emitter: emitter,
            blocks: [[0, 0, 3, 0, 0, 0], [0, 9976, Int(UInt32(bitPattern: -7568)), 512]],
            context: context, state: state(emitter))
        #expect(result.state.position == Motion.Vector(emitter.basePosition) + .init(x: -9976, y: 7568, z: 512))
        #expect(result.diagnostics.isEmpty)
    }

    @Test func convergenceBehaviorUsesRelativeTargetAndReplacesInitialPlacementOverride() throws {
        let emitter = try emitter()
        var initial = state(emitter)
        initial.behaviorParameters[29] = [29, 0, 0, 0, 1024, 0]
        initial.behaviorTargets[29] = .init(x: 999)
        let actor = Motion.Vector(x: -8192, y: -4096), target = Motion.Vector(x: 8192, y: 4096)
        let context = Callback.Context(actorWorld: actor, targetWorld: target, actorIsPlayer: true)
        let result = Callback.configure(emitter: emitter,
            blocks: [[0, 0, 1, 0, 4096, 0], [3, 0, 0, 0, 0]], context: context, state: initial)
        #expect(result.state.behaviorParameters[29] == [29, 16384, 8192, 0, 1024, 0])
        #expect(result.state.behaviorTargets[29] == nil)
        #expect(result.diagnostics.isEmpty)
    }

    @Test func cameraArgumentsAndDepthModesAreConsumedInOriginalOrder() throws {
        let emitter = try emitter()
        let context = Callback.Context(actorWorld: .init(), targetWorld: .init(), actorIsPlayer: true)
        let result = Callback.configure(emitter: emitter, blocks: [[1, 0, 1, 0, 0, 2], [0, 100, 200, 300]], context: context, state: state(emitter))
        #expect(result.cameraSelector == 2 && result.cameraArguments == [0, 100, 200, 300])
        #expect(result.state.position.z == Double(emitter.basePosition[2] - 5120))
        #expect(result.diagnostics.isEmpty)
    }

    @Test func missingAndMalformedArgumentsAreReportedWithoutPretendingSourceParity() throws {
        let emitter = try emitter()
        let context = Callback.Context(actorWorld: .init(), targetWorld: .init(), actorIsPlayer: true)
        let missingVariant = Callback.configure(emitter: emitter, blocks: [[0, 0, 6, 0, 0, 0]], context: context, state: state(emitter))
        #expect(missingVariant.diagnostics.contains { $0.contains("variant 1 missing") })
        let malformed = Callback.configure(emitter: emitter, blocks: [[0, 0]], context: context, state: state(emitter))
        #expect(malformed.diagnostics.contains { $0.contains("expected 6 arguments") })
    }
}
