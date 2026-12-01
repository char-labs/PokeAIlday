import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class EvolutionStoneResources: NSObject {}

@MainActor
struct EvolutionStonePresentationTests {
    /// HGSS party menu for a stone: ABLE!/UNABLE! in place of the HP bar (party_context_menu.c `sub_0207D710`).
    @Test func stonePartyShowsAbleAndUnableInBothLanguages() throws {
        let bundle = Bundle(for: EvolutionStoneResources.self)
        if let galmuri = bundle.url(forResource: "Galmuri11", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(galmuri as CFURL, .process, nil)
        }
        let eevee = GamePokemon(species: "Eevee", level: 20), pidgey = GamePokemon(species: "Pidgey", level: 20)
        let vaporeon = try #require(KantoSpecies.species(dexNumber: 134))
        #expect(EvolutionStonePanel.compatibility(vaporeon) == "사용할 수 있다!")
        #expect(EvolutionStonePanel.compatibility(nil) == "사용할 수 없다!")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pokeailday-evolution-stone-qa")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for language in [AppLanguage.source, .english] {
            try L10n.with(language) {
                let view = EvolutionStonePanel(item: .waterStone, party: [eevee, pidgey],
                    target: { $0.id == eevee.id ? vaporeon : nil }, icon: { _ in AnyView(Color.clear) },
                    onBack: { _ in }, onUse: { _, _ in nil })
                    .environment(\.hgssAssetBundle, bundle)
                let image = try #require(ImageRenderer(content: view).cgImage)
                #expect(image.width == 512 && image.height == 384)
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: folder.appendingPathComponent("party-\(language.rawValue).png"))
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
