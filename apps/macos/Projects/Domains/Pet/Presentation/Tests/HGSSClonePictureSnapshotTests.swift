import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class ClonePictureSnapshotResources: NSObject {}
@MainActor
struct HGSSClonePictureSnapshotTests {
    private func referencePixels(_ image: CGImage) throws -> NSBitmapImageRep {
        try #require(NSBitmapImageRep(cgImage: image).converting(to: .sRGB, renderingIntent: .default))
    }

    @Test func referencePixelsConvertTaggedColorsBeforeComparingChannels() throws {
        let colorSpace = try #require(NSColorSpace.displayP3.cgColorSpace)
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor(srgbRed: 8.0 / 255, green: 56.0 / 255, blue: 49.0 / 255, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        let cg = try #require(context.makeImage())
        var pixel = [UInt](repeating: 0, count: 4)
        try referencePixels(cg).getPixel(&pixel, atX: 0, y: 0)
        for (actual, expected) in zip(pixel.prefix(3), [8, 56, 49]) {
            #expect(abs(Int(actual) - expected) <= 2)
        }
    }

    @Test func minimizeHidesTheOriginalPictureInTheRenderedScene() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 107, bundle: bundle))
        var frame = BattleAnimationFrame(player: GamePokemon(species: "Charizard", level: 42), opponent: GamePokemon(species: "Venusaur", level: 100))
        frame.originalMoveID = 107; frame.originalPlayerActs = true; frame.originalFrame = 17
        frame.originalVisuals = receipt.visualFrame(at: 17)
        #expect(frame.originalVisuals?.actorOpacity == 0)
        let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
        #expect(!scene.nativePokepicCommands.contains { $0.polygonID == 0 })
        let renderer = ImageRenderer(content: scene.environment(\.hgssAssetBundle, bundle)); renderer.scale = 0.5
        let cg = try #require(renderer.cgImage)
        var pixel = [UInt](repeating: 0, count: 4)
        NSBitmapImageRep(cgImage: cg).getPixel(&pixel, atX: 75, y: 96)
        // Original aligned frame1365: the hidden full-size picture exposes BG3 here.
        for (actual, expected) in zip(pixel.prefix(3), [172, 238, 139]) {
            #expect(abs(Int(actual) - expected) <= 2)
        }
    }

    @Test func originalReferenceCasesRenderWithPersistentRolePlayBackgroundFade() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        let player = GamePokemon(species: "Charizard", level: 42)
        let opponent = GamePokemon(species: "Venusaur", level: 100)
        let folder = URL(fileURLWithPath: "/tmp/hgss-original-reference-app")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for move in [104, 107, 193, 272] {
            for playerActs in [true, false] {
                let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: move, actorIsPlayer: playerActs, bundle: bundle))
                for tick in stride(from: 0, through: min(120, receipt.duration), by: 5) {
                    var frame = BattleAnimationFrame(player: player, opponent: opponent)
                    frame.originalMoveID = move; frame.originalPlayerActs = playerActs; frame.originalFrame = tick
                    let visual = receipt.visualFrame(at: tick)
                    frame.originalVisuals = visual
                    if playerActs {
                        frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                        frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                        frame.playerOpacity = visual.actorOpacity; frame.opponentOpacity = visual.targetOpacity
                    } else {
                        frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                        frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                        frame.opponentOpacity = visual.actorOpacity; frame.playerOpacity = visual.targetOpacity
                    }
                    let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                    let cg = try #require(ImageRenderer(content: scene.environment(\.hgssAssetBundle, bundle)).cgImage)
                    if move == 272 && tick == 25 {
                        #expect(visual.backgroundPaletteFades.last { $0.affects(bank: 0) }?.amount == 12)
                        let image = try #require(scene.normalBackgroundImage)
                        let background = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                        let native = try referencePixels(background)
                        let pixels = try referencePixels(cg)
                        // Apply the host's SwiftUI colour conversion to the control too.
                        // macOS 26 and 27 encode these dark channels differently.
                        let control = try #require(ImageRenderer(content: Image(nsImage: image)
                            .resizable().interpolation(.none).frame(width: 512, height: 384)).cgImage)
                        let reference = try referencePixels(control)
                        for (point, expected) in [(CGPoint(x: 120, y: 20), [8, 56, 49]),
                                                  (CGPoint(x: 240, y: 91), [24, 48, 32])] {
                            var source = [UInt](repeating: 0, count: 4)
                            native.getPixel(&source, atX: Int(point.x), y: Int(point.y))
                            // Original Role Play frame1791: check native RGB555 output strictly.
                            for (actual, channel) in zip(source.prefix(3), expected) {
                                #expect(abs(Int(actual) - channel) <= 2)
                            }
                            var rendered = [UInt](repeating: 0, count: 4)
                            var baseline = [UInt](repeating: 0, count: 4)
                            pixels.getPixel(&rendered, atX: Int(point.x) * 2, y: Int(point.y) * 2)
                            reference.getPixel(&baseline, atX: Int(point.x) * 2, y: Int(point.y) * 2)
                            for (actual, channel) in zip(rendered.prefix(3), baseline.prefix(3)) {
                                #expect(abs(Int(actual) - Int(channel)) <= 2, "Scene: \(rendered), control: \(baseline), native: \(source)")
                            }
                        }
                    }
                    let png = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
                    try png.write(to: folder.appendingPathComponent("move-\(move)-\(playerActs ? "player" : "opponent")-\(tick).png"))
                }
            }
        }
    }

    @Test func doubleTeamAndMinimizeCopyTheTransformedActorOnBothSides() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        var actor = GamePokemon(species: "Bulbasaur", level: 42)
        actor.beginTemporaryBattleForm(copyAllMoves: true)
        actor.battleSpeciesName = "Venusaur"
        let target = GamePokemon(species: "Charizard", level: 42)
        let folder = URL(fileURLWithPath: "/tmp/hgss-visual-audit")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for move in [104, 107] {
            for playerActs in [true, false] {
                let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: move, actorIsPlayer: playerActs, bundle: bundle))
                let task = try #require(receipt.script.tasks.first { !$0.sprite && [7, 22].contains($0.id) })
                var frame = BattleAnimationFrame(player: playerActs ? actor : target, opponent: playerActs ? target : actor)
                let tick = task.frame + (move == 104 ? 5 : 10)
                let visual = receipt.visualFrame(at: tick)
                frame.originalMoveID = move; frame.originalPlayerActs = playerActs; frame.originalFrame = tick
                frame.originalVisuals = visual
                if playerActs { frame.playerOpacity = visual.actorOpacity; frame.opponentOpacity = visual.targetOpacity }
                else { frame.opponentOpacity = visual.actorOpacity; frame.playerOpacity = visual.targetOpacity }
                let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                let copies = scene.ghostCommands
                #expect(!copies.isEmpty)
                let expected = try #require(HGSSBattleSpriteStore.image(name: "Venusaur", back: playerActs, bundle: bundle))
                let ghosts = try #require(frame.originalVisuals?.ghosts)
                #expect(copies.count == ghosts.count)
                for (copy, ghost) in zip(copies, ghosts) {
                    let tinted = ghost.paletteTone.map { HGSSGhostPalette.shared.image(expected, tone: $0) } ?? expected
                    #expect(copy.image.tiffRepresentation == tinted.tiffRepresentation)
                }
                let cg = try #require(ImageRenderer(content: scene.environment(\.hgssAssetBundle, bundle)).cgImage)
                let png = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
                try png.write(to: folder.appendingPathComponent("move-\(move)-\(playerActs ? "player" : "opponent")-transformed.png"))
            }
        }
    }

    @Test func rolePlayUsesTemporaryGenderForTheCopiedPicture() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        var target = GamePokemon(species: "Rhyhorn", level: 42, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!)
        #expect(target.gender == .male)
        target.battleGender = .female
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 272, bundle: bundle))
        let scene = HGSSBattleScene(frame: .init(player: GamePokemon(species: "Charizard", level: 42), opponent: target), sprite: { _ in nil }, bundle: bundle)
        // Original NARC5: female back offset17, male14.
        #expect(scene.cloneContext(receipt, at: 0, bundle: bundle).targetActorFacingYOffsetDS == 17)
    }

    @Test func rolePlayCopyUsesDisplayedSpeciesHeightOnBothSides() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        let metadata = try #require(HGSSPokemonPictureMetadata.loadCached(bundle: bundle))
        let actor = GamePokemon(species: "Charizard", level: 42)
        var target = GamePokemon(species: "Bulbasaur", level: 42)
        target.beginTemporaryBattleForm(copyAllMoves: true)
        target.battleSpeciesName = "Venusaur"
        target.battleGender = .female
        for playerActs in [true, false] {
            let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 272, actorIsPlayer: playerActs, bundle: bundle))
            var frame = BattleAnimationFrame(player: playerActs ? actor : target, opponent: playerActs ? target : actor)
            let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
            let context = scene.cloneContext(receipt, at: 0, bundle: bundle)
            let expected = try #require(metadata.record(speciesID: 3)?.spriteYOffset(back: playerActs, female: true))
            #expect(context.targetActorFacingYOffsetDS == expected)
            #expect(context.targetActorFacingYOffsetDS != metadata.record(speciesID: 1)?.spriteYOffset(back: playerActs, female: target.gender == .female))
            let task = try #require(receipt.script.tasks.first { !$0.sprite && $0.id == 70 })
            frame.originalMoveID = 272; frame.originalPlayerActs = playerActs; frame.originalFrame = task.frame + 5
            frame.originalVisuals = receipt.visualFrame(at: task.frame + 5)
            let rendered = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
            let cg = try #require(ImageRenderer(content: rendered.environment(\.hgssAssetBundle, bundle)).cgImage)
            let png = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            let folder = URL(fileURLWithPath: "/tmp/hgss-visual-audit")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appendingPathComponent("move-272-\(playerActs ? "player" : "opponent")-transformed.png"))
        }
    }

    @Test func transformSecondCopyUsesPushedTargetPictureAndFirstCopyStaysOriginal() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        let player = GamePokemon(species: "Charizard", level: 42), opponent = GamePokemon(species: "Venusaur", level: 100)
        for playerActs in [true, false] {
            let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 144, actorIsPlayer: playerActs, bundle: bundle))
            let push = try #require(receipt.script.pictures.first { $0.opcode == 68 })
            let firstCreation = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 0 })
            let secondCreation = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 1 })
            #expect(firstCreation.frame < push.frame && secondCreation.frame >= push.frame)
            let scene = HGSSBattleScene(frame: .init(player: player, opponent: opponent), sprite: { _ in nil }, bundle: bundle)
            func sample(at creation: HGSSMoveCloneTracks.Event) -> HGSSMoveCloneTracks.Sample {
                .init(slot: creation.args[2], source: .actor, snapshotFrame: creation.frame,
                    snapshotPose: .init(center: .zero, back: playerActs), resourceIndex: creation.args[3], center: .zero, visible: true)
            }
            let original = try #require(scene.clonePictureImage(sample(at: firstCreation), receipt: receipt))
            let transformed = try #require(scene.clonePictureImage(sample(at: secondCreation), receipt: receipt))
            let originalName = playerActs ? player.name : opponent.name, targetName = playerActs ? opponent.name : player.name
            let expectedOriginal = try #require(HGSSBattleSpriteStore.image(name: originalName, back: playerActs, tick: 0, bundle: bundle))
            let expectedTarget = try #require(HGSSBattleSpriteStore.image(name: targetName, back: playerActs, tick: 0, bundle: bundle))
            #expect(original.tiffRepresentation == expectedOriginal.tiffRepresentation)
            #expect(transformed.tiffRepresentation == expectedTarget.tiffRepresentation)
            #expect(original.tiffRepresentation != transformed.tiffRepresentation)
        }
    }

    @Test func committedTransformSnapshotDoesNotLeakTargetArtIntoFirstMosaicOrHUDName() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        var player = GamePokemon(species: "Charizard", level: 42)
        let opponent = GamePokemon(species: "Venusaur", level: 100)
        let beforeTransform = player
        player.beginTemporaryBattleForm(copyAllMoves: true)
        player.battleSpeciesName = opponent.name; player.battleGender = opponent.gender
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 144, bundle: bundle))
        let first = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 0 })
        let second = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 1 })
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.originalMoveID = 144; frame.originalPlayerActs = true
        let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
        func sample(_ event: HGSSMoveCloneTracks.Event) -> HGSSMoveCloneTracks.Sample {
            .init(slot:event.args[2],source:.actor,snapshotFrame:event.frame,
                snapshotPose:.init(center:.zero,back:true),resourceIndex:event.args[3],center:.zero,visible:true)
        }
        let oldArt = try #require(HGSSBattleSpriteStore.image(name:"Charizard",back:true,tick:0,bundle:bundle))
        let targetArt = try #require(HGSSBattleSpriteStore.image(name:"Venusaur",back:true,tick:0,bundle:bundle))
        #expect(scene.clonePictureImage(sample(first),receipt:receipt)?.tiffRepresentation == oldArt.tiffRepresentation)
        #expect(scene.clonePictureImage(sample(second),receipt:receipt)?.tiffRepresentation == targetArt.tiffRepresentation)
        let idle = HGSSBattleScene(frame:.init(player:player,opponent:opponent),sprite:{ _ in nil },bundle:bundle)
        var expectedIdlePokemon = GamePokemon(species: "Venusaur", level: 42)
        expectedIdlePokemon.battleGender = player.battleAppearanceGender
        let expectedIdle = HGSSPokemonEntry.image(pokemon: expectedIdlePokemon, back: true, tick: nil, bundle: bundle) ?? targetArt
        #expect(idle.displayImage(player,back:true,tick:0,bundle:bundle)?.tiffRepresentation == expectedIdle.tiffRepresentation)
        #expect(player.name == "Charizard")
        let owner = try #require(receipt.script.tasks.first { !$0.sprite && $0.id == 69 })
        frame.originalFrame = owner.frame + 5; frame.originalVisuals = receipt.visualFrame(at: owner.frame + 5)
        var beforeFrame = frame; beforeFrame.player = beforeTransform
        func rendered(_ state: BattleAnimationFrame) throws -> Data {
            let view = HGSSBattleScene(frame:state,sprite:{ _ in nil },bundle:bundle).environment(\.hgssAssetBundle,bundle)
            let cg = try #require(ImageRenderer(content:view).cgImage)
            return try #require(NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]))
        }
        // Committed target NARC height/gender must not move the first copied actor.
        #expect(try rendered(frame) == rendered(beforeFrame))
    }

}
