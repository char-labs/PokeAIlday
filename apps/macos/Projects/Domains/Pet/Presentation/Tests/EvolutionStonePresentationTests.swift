import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class EvolutionStoneResources: NSObject {}

@MainActor
struct EvolutionStonePresentationTests {
    @Test func originalStonePickerRendersWithSpeciesNamesInBothLanguages() throws {
        let bundle = Bundle(for: EvolutionStoneResources.self)
        if let galmuri = bundle.url(forResource: "Galmuri11", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(galmuri as CFURL, .process, nil)
        }
        let target = try #require(KantoSpecies.species(dexNumber: 134))
        var before = GamePokemon(species: "Eevee", level: 20)
        before.serverStats = try JSONDecoder().decode(GamePokemon.ServerStats.self, from: Data(
            #"{"catalogVersion":"local-v1","dexNumber":133,"ivs":[10,10,10,10,10,10],"nature":"hardy","values":[54,29,27,25,33,29],"captureRate":45}"#.utf8))
        var fixture = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TrainerGame())) as? [String: Any])
        fixture["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([before]))
        fixture["activeID"] = before.id.uuidString
        fixture["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: [.waterStone: 1])))
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fixture))
        let evolved = game.useEvolutionStone(.waterStone, on: before.id, expecting: target.dexNumber)
        #expect(evolved)
        let after = try #require(game.active)
        func sprite(_ name: String) -> NSImage? {
            let dex = KantoSpecies.species(named: name)?.dexNumber
            let url = dex.flatMap { bundle.url(forResource: "menu-\($0)", withExtension: "png") }
            return url.flatMap { NSImage(contentsOf: $0) }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pokeailday-evolution-stone-qa")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for language in [AppLanguage.source, .english] {
            try L10n.with(language) {
                let view = EvolutionStonePanel(item: .waterStone,
                    choices: [.init(pokemon: before, target: target)], sprite: sprite, onBack: { _ in }, onUse: { _, _ in nil })
                    .environment(\.hgssAssetBundle, bundle)
                    .frame(width: 512, height: 384)
                let image = try #require(ImageRenderer(content: view).cgImage)
                #expect(image.width == 512 && image.height == 384)
                let pixels = PixelMeasure(image)
                let spriteRows = pixels.rows(inColumns: 25..<62) {
                    $0.redComponent >= $0.blueComponent && $0.redComponent < 0.75
                }.filter { (105..<146).contains($0) }
                let nameRows = pixels.rows(inColumns: 70..<115) {
                    max($0.redComponent, $0.greenComponent, $0.blueComponent) < 0.25
                }.filter { (105..<146).contains($0) }
                let spriteSpan = try #require(pixels.span(spriteRows))
                let nameSpan = try #require(pixels.span(nameRows))
                #expect(abs(spriteSpan.lowerBound + spriteSpan.upperBound - nameSpan.lowerBound - nameSpan.upperBound) <= 4)
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: folder.appendingPathComponent("picker-\(language.rawValue).png"))

                let result = EvolutionStonePanel.resultSummary(before: before, after: after, sprite: sprite)
                    .padding(HGSS.Metrics.menuSpacing)
                    .frame(width: 512, height: 384, alignment: .topLeading)
                    .background(Color(nsColor: .windowBackgroundColor))
                let resultImage = try #require(ImageRenderer(content: result).cgImage)
                let resultPNG = try #require(NSBitmapImageRep(cgImage: resultImage).representation(using: .png, properties: [:]))
                try resultPNG.write(to: folder.appendingPathComponent("result-\(language.rawValue).png"))
            }
        }
    }

    @Test func stoneIconsLoadAndRenderInTheFieldBag() throws {
        let bundle = Bundle(for: EvolutionStoneResources.self)
        let stones: [InventoryItem] = [.fireStone, .waterStone, .thunderStone, .leafStone, .moonStone]
        let englishNames = ["Fire Stone", "Water Stone", "Thunder Stone", "Leaf Stone", "Moon Stone"]
        for (stone, englishName) in zip(stones, englishNames) {
            let url = try #require(bundle.url(forResource: stone.hgssSpriteName, withExtension: "png"))
            let bitmap = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
            // The original item_icon OBJ (2026-11-29; the app-drawn 30×30 stones were replaced).
            #expect(bitmap.pixelsWide == 32 && bitmap.pixelsHigh == 32)
            #expect(bitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0)
            #expect(bitmap.colorAt(x: 15, y: 15)?.alphaComponent == 1)
            #expect(L10n.with(.english) { stone.displayName } == englishName)
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pokeailday-evolution-stone-qa")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for language in [AppLanguage.source, .english] {
            try L10n.with(language) {
                let entries = stones.map { item in
                    HGSSItemBrowser.Entry(item: item, detail: "×1", explanation: item.effectDescription,
                        actionTitle: L10n.t("사용한다"), canAct: false)
                }
                let inventory = Inventory(stacks: Dictionary(uniqueKeysWithValues: stones.map { ($0, 1) }))
                let browser = HGSSItemBrowser(categories: inventory.fieldBagPockets, category: .constant(.items),
                    entries: entries, money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                    showsBagInspector: true)
                    .environment(\.hgssAssetBundle, bundle)
                let image = try #require(ImageRenderer(content: browser).cgImage)
                #expect(image.width == 512 && image.height == 384)
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: folder.appendingPathComponent("bag-\(language.rawValue).png"))
            }
        }
    }
}
