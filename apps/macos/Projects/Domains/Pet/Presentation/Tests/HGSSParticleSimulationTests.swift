import AppKit
import Foundation
import PetDomain
import Testing
@testable import PetPresentation

private final class MotionResources: NSObject {}

@MainActor
struct HGSSParticleSimulationTests {
    typealias Motion = HGSSParticleSimulation

    private func catalog() throws -> HGSSOriginalMoveEffects {
        try #require(HGSSOriginalMoveEffects.load(bundle: Bundle(for: MotionResources.self)))
    }

    private func fixture(_ overrides: [String: Any] = [:]) throws -> HGSSOriginalMoveEffects.Emitter {
        let bundle = Bundle(for: MotionResources.self)
        let url = try #require(bundle.url(forResource: "HGSSOriginalMoveEffects", withExtension: "json"))
        let data = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let programs = try #require(data["programs"] as? [String: [String: Any]])
        let emitters = try #require(programs["84"]?["emitters"] as? [[String: Any]])
        var fixture = emitters[1]
        let defaults: [String: Any] = ["flags": 1 << 14, "texture": 0, "delay": 0, "life": 2, "particleLife": 3,
            "basePosition": [0, 0, 0], "radius": 0, "length": 0, "axis": [4096, 0, 0],
            "velocityPosition": 0, "velocityAxis": 4096, "attenuation": [0, 0, 0],
            "scale": 1, "alpha": 1, "interval": 1, "emissionCount": 1,
            "rotation": [0, 0, 0], "airResistance": 128, "loopFrames": 1, "color": 1057,
            "scaleCurve": NSNull(), "colorCurve": NSNull(), "alphaCurve": NSNull(), "textureFrames": NSNull(),
            "child": NSNull(), "behaviors": []]
        fixture.merge(defaults) { _, new in new }
        fixture.merge(overrides) { _, new in new }
        return try JSONDecoder().decode(HGSSOriginalMoveEffects.Emitter.self, from: JSONSerialization.data(withJSONObject: fixture))
    }

    @Test func nitroFixedPointNormalizationAndQuantizedTrig() {
        #expect(Motion.Vector(x: 4096, y: 4096, z: 4096).normalized == .init(x: 2365, y: 2365, z: 2365))
        #expect(Motion.Vector(x: -32768, y: 16384, z: 4096).normalized == .init(x: -3641, y: 1820, z: 455))
        #expect(Motion.Vector(x: 1, y: 1, z: 1).normalized == .init(x: 2048, y: 2048, z: 2048))
        #expect(Motion.fixedMultiply(1, 2048) == 1)
        #expect(Motion.fixedMultiply(-1, 2048) == 0)
        #expect(Motion.sine(0) == 0 && Motion.sine(15) == 0 && Motion.sine(16) == 6)
        #expect(Motion.cosine(0) == 4096 && Motion.sine(16384) == 4096)
    }

    @Test func rockSlideCylinderUsesNativeRandomStateAfterFirstEmission() throws {
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 157, actorIsPlayer: true,
            bundle: Bundle(for: MotionResources.self)))
        // Seed 1 advanced twelve draws at the first birth in the pinned original.
        #expect(receipt.motion.randomStates[4] == 823_666_669)
    }

    @Test func seededPlaybackKeepsSpeciesGeometryAndDeterministicParticleTracks() throws {
        let bundle = Bundle(for: MotionResources.self)
        let pairs = [("Diglett", "Onix"), ("Gastly", "Gyarados"), ("Jigglypuff", "Machamp")]
        let seeds: [UInt32] = [1, 42, .max]
        let actorID = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000FF"))
        let targetID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        var saturated: [Int: Int] = [:]
        for (player, opponent) in pairs {
            for playerActs in [true, false] {
                let actor = GamePokemon(species: playerActs ? player : opponent, id: playerActs ? actorID : targetID)
                let target = GamePokemon(species: playerActs ? opponent : player, id: playerActs ? targetID : actorID)
                let actorPoint = try #require(HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle))
                let targetPoint = try #require(HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle))
                let actorDex = try #require(KantoSpecies.species(named: actor.name)?.dexNumber)
                let targetDex = try #require(KantoSpecies.species(named: target.name)?.dexNumber)
                for (move, variant) in [(157, 0), (53, 0), (19, 1)] {
                    func playback(_ seed: UInt32) throws -> HGSSOriginalMovePlayback {
                        try #require(HGSSOriginalMovePlayback.cached(moveID: move, actorIsPlayer: playerActs, animationVariant: variant,
                            actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
                            targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle),
                            actorPicturePoint: actorPoint, targetPicturePoint: targetPoint,
                            actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
                            targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle),
                            actorDex: actorDex, targetDex: targetDex, particleSeed: seed, bundle: bundle))
                    }
                    let baseline = try playback(1)
                    for seed in seeds {
                        let receipt = try playback(seed)
                        #expect(receipt.script.completed)
                        #expect(receipt.actorPicturePoint == actorPoint)
                        #expect(receipt.targetPicturePoint == targetPoint)
                        if receipt.motion.exhaustedPool { saturated[move, default: 0] += 1 }
                        if move == 157, seed != 1 {
                            let changed = receipt.motion.frames != baseline.motion.frames
                            #expect(changed, "Rock Slide seed \(seed), \(actor.name) → \(target.name)")
                        }
                        var projectedParticleCount = 0
                        for tick in 0..<receipt.duration {
                            let visual = receipt.visualFrame(at: tick)
                            #expect(visual.actorOffset.x.isFinite && visual.actorOffset.y.isFinite)
                            #expect(visual.targetOffset.x.isFinite && visual.targetOffset.y.isFinite)
                            for sample in receipt.samples(at: tick) {
                                if let point = receipt.projection(for: sample, at: tick).project(sample.emitterPosition + sample.particle.position) {
                                    projectedParticleCount += 1
                                    #expect(point.x.isFinite && point.y.isFinite)
                                }
                            }
                        }
                        if move != 19 { #expect(projectedParticleCount > 0) }
                    }
                    let repeated = try playback(1).motion.frames == baseline.motion.frames
                    #expect(repeated)
                }
            }
        }
        print("Species/seed cases that reached the particle pool limit by move ID: \(saturated)")
    }

    @Test func selectedEmitterStartsAtScriptFrameAndUsesNativeVelocity() throws {
        let emitter = try fixture(["delay": 3])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter, emitter])
        let instance = Motion.EmitterInstance(emitterIndex: 1, startFrame: 12, positionMode: 17)
        let timeline = Motion.simulate(program, instances: [instance])
        let startsAfterDelay = timeline.frames.prefix(15).allSatisfy { $0.isEmpty }
        #expect(startsAfterDelay)
        let first = try #require(timeline.frames[15].first)
        #expect(first.emitter == 1 && first.positionMode == 17)
        #expect(first.particle.position == .init(x: 4080))
        let second = try #require(timeline.frames[16].first { $0.particle.age == 2 })
        #expect(second.particle.position == .init(x: 8160))
        #expect(timeline.frames.joined().allSatisfy { $0.emitter == 1 })
        #expect(timeline.frames.last?.isEmpty == true)
    }

    @Test func polygonIDsAdvanceAcrossFramesAndResetWithManagerGeneration() throws {
        let emitter = try fixture(["life": 1, "particleLife": 8])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instances = [Motion.EmitterInstance(managerGeneration: 1, emitterIndex: 0, destroyFrame: 2),
            Motion.EmitterInstance(managerGeneration: 2, emitterIndex: 0, startFrame: 2)]
        let timeline = Motion.simulate(program, instances: instances)
        #expect(timeline.frames[0].map(\.particle.polygonID) == [6])
        #expect(timeline.frames[1].map(\.particle.polygonID) == [7])
        #expect(timeline.frames[2].map(\.particle.polygonID) == [6])
    }

    @Test func polygonIDsWrapThroughZeroAndFixedIDsDoNotAdvanceTheCounter() throws {
        let emitter = try fixture(["life": 1, "particleLife": 8, "emissionCount": 60])
        let fixed = try fixture(["life": 1, "flags": (1 << 14) | (1 << 30)])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter, fixed])
        let timeline = Motion.simulate(program, instances: [.init(emitterIndex: 0), .init(emitterIndex: 1)])
        #expect(timeline.frames[0].first?.particle.polygonID == 5)
        #expect(timeline.frames[0].dropFirst().map(\.particle.polygonID) == Array(6...63) + [0, 1])
    }

    @Test func defaultManagerDrawsNewestEmitterBeforeOlderEmitters() throws {
        let emitter = try fixture(["life": 1, "particleLife": 8])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instances = [Motion.EmitterInstance(emitterIndex: 0),
            Motion.EmitterInstance(emitterIndex: 0, startFrame: 1),
            Motion.EmitterInstance(emitterIndex: 0, startFrame: 1)]
        let timeline = Motion.simulate(program, instances: instances)
        #expect(timeline.frames[1].map(\.instanceIndex) == [2, 1, 0])
    }

    @Test func poolAndRandomStateAreSharedAcrossPrograms() throws {
        let emitter = try fixture()
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instances = [Motion.EmitterInstance(programIndex: 8, emitterIndex: 0), Motion.EmitterInstance(programIndex: 9, emitterIndex: 0)]
        let timeline = Motion.simulate(programs: [8: program, 9: program], instances: instances, particleLimit: 1)
        #expect(timeline.exhaustedPool)
        #expect(timeline.frames.allSatisfy { $0.count <= 1 })
        #expect(timeline.frames[0].first?.instanceIndex == 1)
        #expect(timeline.frames[0].first?.programIndex == 9)
        let uncapped = Motion.simulate(programs: [8: program, 9: program], instances: instances)
        #expect(uncapped.frames == Motion.simulate(programs: [8: program, 9: program], instances: instances).frames)
    }

    @Test func separateManagerSlotsHaveIndependentPools() throws {
        let emitter = try fixture()
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instances = [Motion.EmitterInstance(programIndex: 8, managerSlot: 0, emitterIndex: 0),
                         Motion.EmitterInstance(programIndex: 9, managerSlot: 1, emitterIndex: 0)]
        let timeline = Motion.simulate(programs: [8: program, 9: program], instances: instances, particleLimit: 1)
        #expect(timeline.frames[0].count == 2)
        #expect(Set(timeline.frames[0].map { $0.managerSlot }) == Set([0, 1]))
    }

    @Test func creationCallbacksMutateSharedResourceBehaviorsInScriptOrder() throws {
        let emitter = try fixture(["behaviors": [[29, 0, 0, 0, 4096, 0]], "velocityAxis": 0])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instances = [Motion.EmitterInstance(emitterIndex: 0), Motion.EmitterInstance(emitterIndex: 0)]
        let timeline = Motion.simulate(program, instances: instances, update: { index, frame, state in
            if frame == 0 { state.behaviorTargets[29] = .init(x: Double((index + 1) * 4096)) }
        })
        #expect(timeline.frames[0].count == 2)
        #expect(timeline.frames[0].allSatisfy { $0.particle.position.x == 8192 })
    }

    @Test func stopFramePreservesTailsAndCallbackFollowEmitterState() throws {
        let emitter = try fixture(["flags": (1 << 14) | (1 << 15), "life": 60, "particleLife": 20])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instance = Motion.EmitterInstance(emitterIndex: 0, stopFrame: 2)
        let timeline = Motion.simulate(program, instances: [instance], update: { _, frame, state in
            state.position = .init(y: Double(frame * 4096))
        })
        #expect(!timeline.frames[2].isEmpty)
        #expect(timeline.frames[2].allSatisfy { $0.particle.age > 1 && $0.emitterPosition.y == 8192 })
        #expect(timeline.frames.last?.isEmpty == true)
        #expect(timeline.diagnostics.isEmpty)
    }

    @Test func managerDestroyClearsAllParticlesWithoutLifetimeTails() throws {
        let emitter = try fixture(["life": 60, "particleLife": 20])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instance = Motion.EmitterInstance(emitterIndex: 0, destroyFrame: 2)
        let timeline = Motion.simulate(program, instances: [instance])
        #expect(!timeline.frames[1].isEmpty)
        #expect(timeline.frames[2].isEmpty)
        #expect(timeline.duration == 2)
        #expect(timeline.diagnostics.isEmpty)
    }

    @Test func reloadedManagerGenerationResetsMutatedResourceParameters() throws {
        let emitter = try fixture(["behaviors": [[29, 0, 0, 0, 4096, 0]], "velocityAxis": 0, "life": 60])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let instances = [Motion.EmitterInstance(managerGeneration: 1, emitterIndex: 0, destroyFrame: 2),
                         Motion.EmitterInstance(managerGeneration: 2, emitterIndex: 0, startFrame: 2, destroyFrame: 4)]
        let timeline = Motion.simulate(program, instances: instances, update: { index, frame, state in
            if index == 0 && frame == 0 { state.behaviorTargets[29] = .init(x: 16384) }
        })
        #expect(timeline.frames[0].first?.particle.position.x == 16384)
        #expect(timeline.frames[2].first?.managerGeneration == 2)
        #expect(timeline.frames[2].first?.particle.position.x == 0)
        #expect(timeline.frames.last?.isEmpty == true)
    }

    @Test func childrenInheritAnimatedParentValuesAndFiveBitAlpha() throws {
        let emitter = try fixture(["flags": (1 << 14) | (1 << 16), "alpha": 15.0 / 31,
            "child": [6, 0, 2048, 2, 128, 63, 0, 1, 0, 1, 0]])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let timeline = Motion.simulate(program)
        let child = try #require(timeline.frames[0].first { $0.particle.isChild }?.particle)
        #expect(child.scale == 4080.0 / 4096)
        #expect(child.color == 1057)
        #expect(child.opacity == 15.0 / 31)
        #expect(child.animatedScale == 1)
        #expect(child.age == 1)
        #expect(timeline.frames.last?.isEmpty == true)
    }

    @Test func fractionalAnimatedParentScaleIsMultipliedBeforeSourceFixedPointShift() throws {
        let emitter = try fixture(["flags": (1 << 14) | (1 << 16) | (1 << 8),
            "scaleCurve": [2048,2048,2048,128,128], "scaleFlags": 0,
            "child": [0,0,0,2,0,64,0,1,0,1,0]])
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let motion = Motion.simulate(program)
        let parent = try #require(motion.frames[0].first { !$0.particle.isChild }?.particle)
        let child = try #require(motion.frames[0].first { $0.particle.isChild }?.particle)
        let animated = (Int(parent.scale * 4096) * 2048) >> 12
        let expected = (animated * 65) >> 6
        #expect(expected > 0)
        #expect(child.scale == Double(expected) / 4096)
        // Swift shifts bind tighter than multiplication. Without explicit product
        // parentheses every parent animation below1 produced a zero-sized child.
        #expect(child.scale != Double(Int(parent.scale * 4096) * (2048 >> 12)))
    }
    @Test func originalRazorWindChildrenHaveNonzeroSourceScale() throws {
        let program = try #require(catalog().programs["44"])
        let motion = Motion.simulate(program, instances: [.init(emitterIndex: 1)])
        let visible = motion.frames.joined().filter { $0.particle.isChild && $0.particle.opacity > 0 }
        #expect(!visible.isEmpty)
        #expect(visible.allSatisfy { $0.particle.scale > 0 })
    }

    @Test func emitterManagerLimitIsReportedInsteadOfReseedingEachEmitter() throws {
        let emitter = try fixture()
        let program = HGSSOriginalMoveEffects.Program(textures: ["fixture"], emitters: [emitter])
        let timeline = Motion.simulate(program, instances: (0..<21).map { _ in Motion.EmitterInstance(emitterIndex: 0) })
        #expect(timeline.diagnostics.contains { $0.contains("emitter pool exhausted") })
        #expect(timeline.frames[0].count == 20)
    }

    @Test func originalRandomSequenceDoesNotUseCombatRandom() {
        var random = Motion.Random(state: 1)
        #expect(random.bits(32) == 0x79faa888)
        #expect(random.bits(32) == 0xeb1fbc9b)
        #expect(random.bits(32) == 0x891fb72a)
    }

    @Test func originalBehaviorEquations() {
        var particle = Motion.Particle(position: .init(x: 4096, y: 8192, z: 12288),
            velocity: .init(x: 1024, y: -1024, z: 512), life: 20, scale: 1,
            rotation: 0, angularVelocity: 0, texture: 0, color: 32767, alpha: 1)
        var random = Motion.Random(state: 1)
        let gravity = Motion.applyBehaviors([[24, 0, -64, 32, 0]], to: &particle, base: .init(), random: &random)
        #expect(gravity == .init(y: -64, z: 32))
        let magnet = Motion.applyBehaviors([[26, 8192, 0, 4096, 2048, 0]], to: &particle, base: .init(), random: &random)
        #expect(magnet == .init(x: 1536, y: -3584, z: -4352))
        _ = Motion.applyBehaviors([[29, 8192, 0, 4096, 2048, 0]], to: &particle, base: .init(), random: &random)
        #expect(particle.position == .init(x: 6144, y: 4096, z: 8192))
        particle.position.y = -2048
        _ = Motion.applyBehaviors([[28, 0, 2048, 1]], to: &particle, base: .init(y: 1024), random: &random)
        #expect(particle.position.y == -1024)
        #expect(particle.velocity.y == 512)
        _ = Motion.applyBehaviors([[27, 16384, 2]], to: &particle, base: .init(), random: &random)
        #expect(abs(particle.position.x - 1024) <= 1)
        #expect(abs(particle.position.y - 6144) <= 1)
    }

    @Test func originalCurvesDoNotUseUniformTextureFrameTiming() {
        #expect(Motion.animationCurve([0, 4096, 0, 64, 192], phase: 32.0 / 255, divisor: 4096) == 0.5)
        #expect(Motion.animationCurve([0, 4096, 0, 64, 192], phase: 128.0 / 255, divisor: 4096) == 1)
        #expect(Motion.animationCurve([0, 4096, 0, 64, 192], phase: 1, divisor: 4096) == 0)
    }

    @Test func simulationSeeksDeterministicallyAndIncludesChildren() throws {
        let program = try #require(catalog().program(for: 53))
        let first = Motion.simulate(program)
        let second = Motion.simulate(program)
        #expect(first.frames == second.frames)
        #expect(first.frames.joined().contains { $0.particle.isChild })
        #expect(first.frames.last?.isEmpty == true)
        let otherSeed = Motion.simulate(program, seed: 2)
        #expect(first.frames != otherSeed.frames)
    }

    @Test func everyExportedProgramHasFiniteSourceMotionAndValidTextures() throws {
        let catalog = try catalog()
        var shapes = Set<Int>(), behaviors = Set<Int>()
        for program in catalog.programs.values {
            for emitter in program.emitters {
                shapes.insert(emitter.flags & 15)
                behaviors.formUnion(emitter.behaviors.map { $0[0] })
                #expect(emitter.axis.count == 3 && emitter.basePosition.count == 3)
                #expect(emitter.attenuation.count == 3 && emitter.rotation.count == 3)
                if let child = emitter.child { #expect(child.count == 11) }
            }
            let timeline = Motion.simulate(program)
            #expect(timeline.frames.last?.isEmpty == true)
            #expect(timeline.frames.joined().allSatisfy { sample in
                let p = sample.particle
                return program.textures.indices.contains(p.texture)
                    && p.position.x.isFinite && p.position.y.isFinite && p.position.z.isFinite
                    && p.scale.isFinite && p.animatedScale.isFinite && p.animatedAlpha.isFinite
            })
        }
        #expect(shapes == Set(0...9))
        #expect(behaviors == Set(24...29))
    }
}
