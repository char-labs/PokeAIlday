import AppKit
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class NativePlaybackResources: NSObject {}

@MainActor
struct HGSSOriginalMovePlaybackTests {
    @Test func supersonicReturnsItsPaletteWhenItsTravelEmitterActuallyFinishes() throws {
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 48, bundle: bundle))
        let restoring = try #require(receipt.script.tasks.first { $0.id == 33 && $0.arguments[2] == 12 })
        #expect(restoring.frame == 55)
    }

    private var bundle: Bundle { Bundle(for: NativePlaybackResources.self) }

    @Test(arguments: [true, false]) func strugglePlaysBundledAnimation(playerActs: Bool) throws {
        let playback = try #require(HGSSOriginalMovePlayback.cached(moveID: 165, actorIsPlayer: playerActs, movePower: 50, bundle: bundle))
        #expect(playback.sourceScriptID == 165)
        #expect(playback.script.completed)
        #expect((0..<playback.duration).contains { tick in
            playback.samples(at: tick).contains { $0.particle.opacity > 0 }
        })
    }

    @Test func orbitingEmitterDeletesBeforeUpdatingItsCompletedOrbit() throws {
        for side in [true, false] {
            let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 463, actorIsPlayer: side, bundle: bundle))
            //26698 advances the interpolation once during construction. Native seed1
            //has232 drawn particles at tick72 after the first completed emitter deletion.
            #expect(receipt.motion.frames[72].count == 232)
        }
    }

    @Test func orbitingEmitterPreservesCreationDepthWhenItsCenterChangesSides() throws {
        for side in [true, false] {
            let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 463, actorIsPlayer: side, bundle: bundle))
            let first = try #require(receipt.motion.frames[32].first)
            //26698/26628 write emitter X/Y only. The target-centered orbit does not change Z.
            #expect(first.emitterPosition.z == (side ? 64 : -5248))
        }
    }

    @Test func bulletSeedDeletesTravelEmittersBeforeTheirFinalParticleUpdate() throws {
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 331, bundle: bundle))
        // Pinned original SPL seed1 trace: tick18 has consumed146 RNG steps;
        // the oldest travel particle is deleted by task65 before alpha animation.
        var expected: UInt32 = 1
        for _ in 0..<146 { expected = expected &* 0x5eedf715 &+ 0x1b0cb173 }
        #expect(receipt.motion.randomStates[18] == expected)
        let newestSeed = try #require(receipt.motion.frames[20].first)
        #expect(newestSeed.particle.rotation == 33965)
    }

    @Test func secretPowerSelectsTheOriginalGrassScriptWithoutReplacingMovePower() throws {
        let player = GamePokemon(species: "Charizard", level: 42, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!)
        let opponent = GamePokemon(species: "Venusaur", level: 100, id: UUID(uuidString: "00000000-0000-0000-0000-0000000001FF")!)
        let folder = URL(fileURLWithPath: "/tmp/hgss-secret-power-reference")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var records: [[String: Any]] = []
        for playerActs in [true, false] {
            let actor = playerActs ? player : opponent, target = playerActs ? opponent : player
            let secret = try #require(HGSSOriginalMovePlayback.cached(moveID: 290, actorIsPlayer: playerActs,
                actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
                targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle), movePower: 70,
                actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle),
                targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle),
                actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
                targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle),
                actorDex: playerActs ? 6 : 3, targetDex: playerActs ? 3 : 6, bundle: bundle))
            let needle = try #require(HGSSOriginalMovePlayback.cached(moveID: 302, actorIsPlayer: playerActs, bundle: bundle))
            #expect(secret.sourceScriptID == 302 && secret.movePower == 70)
            #expect(secret.script.emitters.map(\.resourceIndex) == needle.script.emitters.map(\.resourceIndex))
            #expect(secret.script.commandFrames == needle.script.commandFrames)
            let peak = secret.motion.frames.indices.max { secret.motion.frames[$0].count < secret.motion.frames[$1].count } ?? 0
            var samples: [[String: Any]] = []
            for tick in Set([secret.duration / 4, secret.duration / 2, peak]).sorted() {
                var frame = BattleAnimationFrame(player: player, opponent: opponent)
                frame.originalMoveID = 290; frame.originalPlayerActs = playerActs; frame.originalFrame = tick; frame.originalMovePower = 70
                let visual = secret.visualFrame(at: tick); frame.originalVisuals = visual
                if playerActs {
                    frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                    frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                } else {
                    frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                    frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                }
                let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle))
                renderer.scale = 0.5
                let cg = try #require(renderer.cgImage)
                let name = "move-290-\(playerActs ? "player" : "opponent")-\(tick)-grass.png"
                try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                samples.append(["tick": tick, "file": name])
            }
            records.append(["move": 290, "playerActs": playerActs, "variant": 0, "sourceScriptID": secret.sourceScriptID,
                "duration": secret.duration, "renderedFrames": samples,
                "commandFrames": Dictionary(uniqueKeysWithValues: secret.script.commandFrames.map { (String($0.key), $0.value) }),
                "evidence": "post-fix GRASS renderer; not battle outcome parity"])
        }
        try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys]).write(to: folder.appendingPathComponent("manifest.json"))
    }

    @Test func confusionUsesTheFirstStoredPaletteOnBothSides() throws {
        let player = GamePokemon(species: "Charizard", level: 42, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!)
        let opponent = GamePokemon(species: "Venusaur", level: 100, id: UUID(uuidString: "00000000-0000-0000-0000-0000000001FF")!)
        let folder = URL(fileURLWithPath: "/tmp/hgss-confusion-reference")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var records: [[String: Any]] = []
        for playerActs in [true, false] {
            let actor = playerActs ? player : opponent, target = playerActs ? opponent : player
            let secret = try #require(HGSSOriginalMovePlayback.cached(moveID: 93, actorIsPlayer: playerActs,
                actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
                targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle), movePower: 50,
                actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle),
                targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle),
                actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
                targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle),
                actorDex: playerActs ? 6 : 3, targetDex: playerActs ? 3 : 6, bundle: bundle))
            let peak = secret.motion.frames.indices.max { secret.motion.frames[$0].count < secret.motion.frames[$1].count } ?? 0
            var samples: [[String: Any]] = []
            for tick in Set([secret.duration / 4, secret.duration / 2, peak]).sorted() {
                var frame = BattleAnimationFrame(player: player, opponent: opponent)
                frame.originalMoveID = 93; frame.originalPlayerActs = playerActs; frame.originalFrame = tick; frame.originalMovePower = 50
                let visual = secret.visualFrame(at: tick); frame.originalVisuals = visual
                if playerActs {
                    frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                    frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                } else {
                    frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                    frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                }
                let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle))
                renderer.scale = 0.5
                let cg = try #require(renderer.cgImage)
                if tick == secret.duration / 2 {
                    var pixel = [UInt](repeating: 0, count: 4)
                    NSBitmapImageRep(cgImage: cg).getPixel(&pixel, atX: 128, y: 20)
                    #expect(pixel.prefix(3).allSatisfy { $0 < 40 })
                }
                let name = "move-93-\(playerActs ? "player" : "opponent")-\(tick)-first16.png"
                try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                samples.append(["tick": tick, "file": name])
            }
            records.append(["move": 93, "playerActs": playerActs, "variant": 0, "sourceScriptID": secret.sourceScriptID,
                "duration": secret.duration, "renderedFrames": samples,
                "commandFrames": Dictionary(uniqueKeysWithValues: secret.script.commandFrames.map { (String($0.key), $0.value) }),
                "evidence": "post-fix first-stored-palette renderer; not battle outcome parity"])
        }
        try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys]).write(to: folder.appendingPathComponent("manifest.json"))
    }

    @Test func allMoveScriptsProduceReceiptsForBothSidesAndReportActualGaps() throws {
        var results: [[String: Any]] = []
        let player = GamePokemon(species:"Bulbasaur",level:50)
        let opponent = GamePokemon(species:"Geodude",level:50)
        for id in 1...467 {
            for actorIsPlayer in [true, false] {
                for variant in [0, 1] {
                    let playback = try #require(HGSSOriginalMovePlayback.cached(moveID: id, actorIsPlayer: actorIsPlayer,
                        animationVariant: variant,
                        actorFootDistanceDS:HGSSPokemonPictureMetadata.footDistance(pokemon:actorIsPlayer ? player : opponent,back:actorIsPlayer,bundle:bundle),
                        targetFootDistanceDS:HGSSPokemonPictureMetadata.footDistance(pokemon:actorIsPlayer ? opponent : player,back:!actorIsPlayer,bundle:bundle),
                        movePower:id == 222 ? 70 : nil,
                        actorPicturePoint:HGSSPokemonPictureMetadata.picturePoint(pokemon:actorIsPlayer ? player : opponent,back:actorIsPlayer,bundle:bundle),
                        targetPicturePoint:HGSSPokemonPictureMetadata.picturePoint(pokemon:actorIsPlayer ? opponent : player,back:!actorIsPlayer,bundle:bundle),
                        actorShadowHeightDS:HGSSPokemonPictureMetadata.shadowHeight(pokemon:actorIsPlayer ? player : opponent,back:actorIsPlayer,bundle:bundle),
                        targetShadowHeightDS:HGSSPokemonPictureMetadata.shadowHeight(pokemon:actorIsPlayer ? opponent : player,back:!actorIsPlayer,bundle:bundle),
                        actorDex: KantoSpecies.species(named: actorIsPlayer ? player.name : opponent.name)?.dexNumber,
                        targetDex: KantoSpecies.species(named: actorIsPlayer ? opponent.name : player.name)?.dexNumber, bundle:bundle))
                    #expect(!playback.diagnostics.contains { $0.hasPrefix("Unimplemented") || $0.contains(" is unsupported") },
                        "Missing move \(id), variant \(variant), player side \(actorIsPlayer): \(playback.diagnostics)")
                    #expect(playback.script.completed, "Move \(id), variant \(variant) did not finish decoding")
                    #expect(playback.duration > 0 && playback.duration < 7200)
                    #expect(playback.motion.frames.joined().allSatisfy { sample in
                        guard let program = playback.programs[sample.programIndex] else { return false }
                        return program.textures.indices.contains(sample.particle.texture)
                            && sample.particle.position.x.isFinite && sample.particle.position.y.isFinite && sample.particle.position.z.isFinite
                    })
                    results.append(["move": id, "playerActs": actorIsPlayer, "variant": variant, "frames": playback.duration,
                        "emitters": playback.script.emitters.count, "tasks": playback.script.tasks.count,
                        "diagnostics": playback.diagnostics])
                }
            }
        }
        try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: "/tmp/hgss-native-playback-coverage.json"))
    }

    @Test func sourceSPAAnchorsDoNotFollowBodyPlacementOrNARCPictureHeight() throws {
        for moveID in [53, 85] {
            let canonical = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID,
                actorPoint: CGPoint(x: 128, y: 220), targetPoint: CGPoint(x: 384, y: 120),
                actorPicturePoint: CGPoint(x: 128, y: 224), targetPicturePoint: CGPoint(x: 384, y: 100),
                actorShadowHeightDS: 0, targetShadowHeightDS: 0, bundle: bundle))
            let shiftedPictures = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID,
                actorPoint: CGPoint(x: 100, y: 260), targetPoint: CGPoint(x: 400, y: 80),
                actorPicturePoint: CGPoint(x: 128, y: 250), targetPicturePoint: CGPoint(x: 384, y: 76),
                actorShadowHeightDS: 15, targetShadowHeightDS: -5, bundle: bundle))
            // Samples include emitter positions as well as all particle trajectories:
            // neither body shakes nor species-specific picture baselines retarget SPL.
            #expect(canonical.motion.frames == shiftedPictures.motion.frames)
            #expect(canonical.actorPicturePoint != shiftedPictures.actorPicturePoint)
            #expect(canonical.actorPoint != shiftedPictures.actorPoint)
        }
    }

    @Test func sourceParticleOrderAndTailsAreUsedRatherThanEverySPAEmitter() throws {
        let fire = try #require(HGSSOriginalMovePlayback.cached(moveID: 53, bundle: bundle))
        #expect(fire.script.emitters.map(\.emitterIndex) == [1, 0])
        #expect(fire.script.emitters[1].frame - fire.script.emitters[0].frame == 52)
        let water = try #require(HGSSOriginalMovePlayback.cached(moveID: 55, bundle: bundle))
        #expect(water.script.emitters.map(\.emitterIndex) == [2, 0, 1])
        let enemyWater = try #require(HGSSOriginalMovePlayback.cached(moveID: 55, actorIsPlayer: false, bundle: bundle))
        #expect(enemyWater.script.emitters.map(\.emitterIndex) == [5, 0, 1])
        #expect(fire.duration >= fire.motion.duration)
    }

    @Test func nativeParticleFramesPaintVisiblePixelsAndPreserveWaterColor() throws {
        let folder = URL(fileURLWithPath: "/tmp/hgss-native-review", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for id in [22, 33, 53, 55, 84, 103] {
            for playerActs in [true, false] {
                let playback = try #require(HGSSOriginalMovePlayback.cached(moveID: id, actorIsPlayer: playerActs, bundle: bundle))
                let actor = playerActs ? HGSSBattleLayout.playerTarget : HGSSBattleLayout.opponentTarget
                let target = playerActs ? HGSSBattleLayout.opponentTarget : HGSSBattleLayout.playerTarget
                var anyVisible = false
                for (index, event) in playback.script.emitters.enumerated() {
                    let emitter = playback.programs[event.resourceIndex]!.emitters[event.emitterIndex]
                    let tick = event.frame + emitter.delay + max(1, emitter.particleLife / 3)
                    let view = HGSSOriginalParticleOverlay(progress: Double(tick) / Double(playback.duration), source: actor,
                        target: target, reducedMotion: false, moveID: id, actorIsPlayer: playerActs, tick: tick, bundle: bundle)
                        .frame(width: 512, height: 384)
                    let image = try #require(ImageRenderer(content: view).cgImage)
                    let bitmap = NSBitmapImageRep(cgImage: image)
                    for y in stride(from: 0, to: 384, by: 2) {
                        for x in stride(from: 0, to: 512, by: 2) {
                            if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.01 { anyVisible = true }
                        }
                    }
                    try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("move-\(id)-\(playerActs ? "player" : "opponent")-\(index).png"))
                }
                #expect(anyVisible, "Native move \(id), player \(playerActs) is blank")
            }
        }
    }

    @Test func solarBeamUsesSourceHiddenHealthPanels() throws {
        let player = GamePokemon(species: "Venusaur", level: 42)
        let opponent = GamePokemon(species: "Venusaur", level: 100)
        let base = BattleAnimationFrame(player: player, opponent: opponent)
        func bitmap(_ frame: BattleAnimationFrame) throws -> NSBitmapImageRep {
            let view = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)
            return NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: view).cgImage))
        }
        let reference = try bitmap(base)
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 76, animationVariant: 1, bundle: bundle))
        for tick in [10, 30, 60] {
            var frame = base
            frame.originalMoveID = 76; frame.originalPlayerActs = true
            frame.originalAnimationVariant = 1; frame.originalFrame = tick
            let rendered = try bitmap(frame)
            try rendered.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/hgss-solar-hud-\(tick).png"))
            try reference.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/hgss-solar-hud-reference.png"))
            for rect in [CGRect(x: 30, y: 56, width: 184, height: 36), CGRect(x: 310, y: 212, width: 180, height: 60)] {
                var changed = 0
                for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: 2) {
                    for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 2) {
                        let lhs = try #require(reference.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                        let rhs = try #require(rendered.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                        if abs(lhs.redComponent - rhs.redComponent) > 1.0 / 255
                            || abs(lhs.greenComponent - rhs.greenComponent) > 1.0 / 255
                            || abs(lhs.blueComponent - rhs.blueComponent) > 1.0 / 255 { changed += 1 }
                    }
                }
                #expect(changed > 0, "Solar Beam must hide the idle HUD at frame \(tick)")
            }
        }
        #expect(receipt.script.completed)
    }

    @Test func originalDigCropChangesBodyPixelsWithoutMovingHealthPanels() throws {
        let player = GamePokemon(species: "Bulbasaur", level: 5)
        let opponent = GamePokemon(species: "Geodude", level: 5)
        let foot = try #require(HGSSPokemonPictureMetadata.footDistance(pokemon: player, back: true, bundle: bundle))
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 91, actorFootDistanceDS: foot,
            targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: opponent, back: false, bundle: bundle), bundle: bundle))
        let task = try #require(receipt.script.tasks.first(where: { !$0.sprite && $0.id == 67 }))
        func render(_ frame: BattleAnimationFrame) throws -> NSBitmapImageRep {
            NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)).cgImage))
        }
        var base = BattleAnimationFrame(player: player, opponent: opponent)
        base.originalMoveID = 91; base.originalPlayerActs = true; base.originalFrame = 0
        let reference = try render(base)
        var cropped = base
        cropped.originalMoveID = 91; cropped.originalPlayerActs = true; cropped.originalFrame = task.frame + 40
        let visual = receipt.visualFrame(at: cropped.originalFrame!)
        #expect(visual.actorCrop?.height == 30)
        cropped.originalVisuals = visual; cropped.playerX = visual.actorOffset.x; cropped.playerY = visual.actorOffset.y
        cropped.opponentX = visual.targetOffset.x; cropped.opponentY = visual.targetOffset.y
        let bitmap = try render(cropped)
        var bodyChanges = 0
        for y in stride(from: 140, to: 284, by: 2) { for x in stride(from: 20, to: 230, by: 2) {
            if reference.colorAt(x: x, y: y) != bitmap.colorAt(x: x, y: y) { bodyChanges += 1 }
        } }
        #expect(bodyChanges > 50)
        var healthChanges = 0
        for y in stride(from: 212, to: 266, by: 2) { for x in stride(from: 310, to: 490, by: 2) {
            if reference.colorAt(x: x, y: y) != bitmap.colorAt(x: x, y: y) { healthChanges += 1 }
        } }
        #expect(healthChanges == 0)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/hgss-dig-crop-integration.png"))
    }

    @Test func spriteAnchorFamiliesStaySeparateFromSPLAndOpaqueFootRows() throws {
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID:53,
            actorPicturePoint:CGPoint(x:128,y:260),targetPicturePoint:CGPoint(x:384,y:144),bundle:bundle))
        #expect(receipt.spritePoints(taskID:1).target == CGPoint(x:384,y:96))
        #expect(receipt.spritePoints(taskID:5).target == CGPoint(x:384,y:144))
        #expect(receipt.spritePoints(taskID:6).actor == CGPoint(x:128,y:260))
        #expect(receipt.spritePoints(taskID:-1).target == CGPoint(x:384,y:96))
        let enemy = try #require(HGSSOriginalMovePlayback.cached(moveID:53,actorIsPlayer:false,
            actorPicturePoint:CGPoint(x:384,y:100),targetPicturePoint:CGPoint(x:128,y:260),bundle:bundle))
        #expect(enemy.spritePoints(taskID:2).actor == CGPoint(x:384,y:96))
        #expect(enemy.spritePoints(taskID:17).target == CGPoint(x:128,y:260))
    }

    @Test func taskTransformsAreReversibleAndReducedMotionIsStatic() {
        let tasks = [
            HGSSMoveScript.TaskEvent(frame: 0, id: 57, arguments: [4, 14, -8, 258], duration: 6),
            HGSSMoveScript.TaskEvent(frame: 6, id: 57, arguments: [4, -14, 8, 258], duration: 6)
        ]
        let outgoing = HGSSMoveTaskVisuals.frame(tasks: tasks, at: 3)
        #expect(outgoing.actorOffset == CGPoint(x: 28, y: -16))
        #expect(HGSSMoveTaskVisuals.frame(tasks: tasks, at: 10).actorOffset == .zero)
        #expect(HGSSMoveTaskVisuals.frame(tasks: tasks, at: 3, reducedMotion: true) == .init())
        #expect(HGSSMoveTaskVisuals.frame(tasks: tasks, at: 3, attackerIsPlayer: false).actorOffset.x == -28)
        let growth = HGSSMoveTaskVisuals.frame(tasks: [.init(frame: 0, id: 13, arguments: [], duration: 33)], at: 6)
        #expect(growth.actorScale.width > 1)
    }
}
