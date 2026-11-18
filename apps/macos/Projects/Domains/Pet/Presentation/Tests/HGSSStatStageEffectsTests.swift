import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class StatStageEffectResources: NSObject {}
@MainActor
struct HGSSStatStageEffectsTests {
    @Test func commonScriptsUseOriginalNativeTasksAssetsAndDirections() throws {
        let up = HGSSStatStageEffects.timeline(direction: .increase)
        let down = HGSSStatStageEffects.timeline(direction: .decrease)
        #expect(up.scriptMember == 12 && up.nativeTask == 80 && up.soundID == 2059)
        #expect(down.scriptMember == 13 && down.nativeTask == 81 && down.soundID == 2058)
        #expect(up.sample(at: 0) == nil && up.sample(at: 1)?.scrollDS.y == 6)
        #expect(down.sample(at: 1)?.scrollDS.y == -6)
        #expect(up.sample(at: 24)?.alphaA == 11)
        #expect(down.sample(at: 35)?.clonesHidden == false)
        #expect(down.sample(at: 36)?.clonesHidden == true)
        #expect(down.sample(at: 36)?.windowEnabled == false)
        #expect(down.sample(at: 37) == nil)
        let catalog = try #require(HGSSMoveObjectWindowTracks.Catalog.load(bundle: Bundle(for: StatStageEffectResources.self)))
        #expect(catalog.resources["0"]?.characterID == 54 && catalog.resources["0"]?.paletteID == 294)
        #expect(catalog.resources["1"]?.characterID == 48 && catalog.resources["1"]?.paletteID == 291)
    }
    @Test func sceneDisplaysStatPageWithoutMoveOrHPChangeAndKeepsHUDIntact() throws {
        let bundle = Bundle(for: StatStageEffectResources.self)
        let player = GamePokemon(species: "Charizard", level: 42)
        let opponent = GamePokemon(species: "Venusaur", level: 100)
        let base = BattleAnimationFrame(player: player, opponent: opponent)
        func render(_ frame: BattleAnimationFrame) throws -> NSBitmapImageRep {
            let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)
            return NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: scene).cgImage))
        }
        let original = try render(base)
        var dropped = base
        dropped.statStage = .init(isPlayer: false, direction: .decrease, frame: 5)
        let rendered = try render(dropped)
        var changes = 0
        for y in stride(from: 32, to: 180, by: 2) { for x in stride(from: 290, to: 480, by: 2) {
            if original.colorAt(x: x, y: y) != rendered.colorAt(x: x, y: y) { changes += 1 }
        } }
        #expect(changes > 50)
        for rect in [HGSSBattleLayout.playerHUD, HGSSBattleLayout.opponentHUD] {
            var hudChanges = 0
            for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: 4) {
                for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 4) {
                    if original.colorAt(x: x, y: y) != rendered.colorAt(x: x, y: y) { hudChanges += 1 }
                }
            }
            #expect(hudChanges == 0)
        }
        dropped.statStage = .init(isPlayer: false, direction: .decrease, frame: 36)
        let restored = try render(dropped)
        #expect(restored.representation(using: .png, properties: [:]) == original.representation(using: .png, properties: [:]))
    }

    @Test func statLinesUsePictureMaskAndRealScrollingArtwork() throws {
        let bundle = Bundle(for: StatStageEffectResources.self)
        let context = try #require(CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 320,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.gray.cgColor); context.fill(CGRect(x: 10, y: 10, width: 60, height: 60))
        let picture = NSImage(cgImage: try #require(context.makeImage()), size: CGSize(width: 80, height: 80))
        let down = try #require(HGSSStatStageEffects.image(direction: .decrease, picture: picture, center: .init(x: 256, y: 192), at: 5, bundle: bundle))
        let up = try #require(HGSSStatStageEffects.image(direction: .increase, picture: picture, center: .init(x: 256, y: 192), at: 5, bundle: bundle))
        let lower = try #require(HGSSStatStageEffects.image(direction: .decrease, picture: picture, center: .init(x: 256, y: 192), at: 12, bundle: bundle))
        let d = try #require(down.tiffRepresentation), u = try #require(up.tiffRepresentation), l = try #require(lower.tiffRepresentation)
        #expect(d != u && d != l)
        let bitmap = try #require(NSBitmapImageRep(data: d))
        #expect(bitmap.pixelsWide == 256 && bitmap.pixelsHigh == 192)
        #expect(bitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0)
        #expect(bitmap.colorAt(x: 128, y: 96)?.alphaComponent == 1)
        #expect(HGSSStatStageEffects.image(direction: .decrease, picture: picture, center: .zero, at: 36, bundle: bundle) == nil)
    }
}
