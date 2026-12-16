import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class RevivalResources: NSObject {}

@MainActor
struct RevivalItemPresentationTests {
    @Test func originalIconsLoadAndShopShowsBothMedicines() throws {
        let bundle = Bundle(for: RevivalResources.self)
        for item in [InventoryItem.revive, .revivalHerb] {
            let url = try #require(bundle.url(forResource: item.hgssSpriteName, withExtension: "png"))
            let image = try #require(NSImage(contentsOf: url))
            #expect(image.size == NSSize(width: 32, height: 32))
            #expect(item.effectDescription.contains("기절"))
        }
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = bundle.url(forResource: font, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        let entries = [InventoryItem.revive, .revivalHerb].map { item in
            HGSSItemBrowser.Entry(item: item, detail: HGSSCurrency.yen.amount(StoreCatalog.offer(for: item)!.price),
                explanation: item.effectDescription, actionTitle: "1개 구입", canAct: true)
        }
        let browser = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
            entries: entries, money: 10_000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in })
            .environment(\.hgssAssetBundle, bundle)
        let renderer = ImageRenderer(content: browser)
        let image = try #require(renderer.cgImage)
        #expect(image.width == 512 && image.height == 384)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("poke-revival-item-qa")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            .write(to: folder.appendingPathComponent("shop-revival-items.png"))
    }

    @Test func previewMatchesActualUseAndRefreshesEligibilityAfterRevival() throws {
        for item in [InventoryItem.revive, .revivalHerb] {
            var game = try fixture(stock: [item: 2])
            let target = game.pokemon[1]
            let options = RecoveryItemOptions.local(item: item, game: game)
            #expect(options.targets[0].canUse == false && options.targets[0].reason == "NOT_FAINTED")
            #expect(options.targets[1].canUse && options.targets[1].moves.isEmpty)
            game.performLocalCommand(.useItem(item, on: target.id, moveSlot: nil))
            #expect(game.pokemon[1].hp == item.revivalHP(maximumHP: target.maxHP))
            let refreshed = RecoveryItemOptions.local(item: item, game: game)
            #expect(!refreshed.targets[1].canUse && refreshed.targets[1].reason == "NOT_FAINTED")
        }
    }

    @Test func noStockAndForcedSwitchDisableTargetsAndNeverConsumeTurn() throws {
        let empty = try fixture(stock: [:])
        #expect(RecoveryItemOptions.local(item: .revive, game: empty).targets.allSatisfy { !$0.canUse && $0.reason == "NO_STOCK" })
        var forced = try fixture(stock: [.revive: 1], forcedSwitch: true)
        #expect(RecoveryItemOptions.local(item: .revive, game: forced).targets.allSatisfy { !$0.canUse && $0.reason == "MUST_SWITCH" })
        let battle = forced.battle
        forced.performLocalCommand(.useItem(.revive, on: forced.pokemon[1].id, moveSlot: nil))
        #expect(forced.battle == battle && forced.pokemon[1].hp == 0)
        #expect(forced.inventory.quantity(of: .revive) == 1)
    }

    private func fixture(stock: [InventoryItem: Int], forcedSwitch: Bool = false) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        var alive = try #require(game.active)
        alive.hp = 1
        var fainted = GamePokemon(species: "Charmander", level: 20)
        fainted.hp = 0
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([alive, fainted]))
        json["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: stock)))
        if forcedSwitch {
            var battle = BattleState(wild: GamePokemon(species: "Pidgey"), log: "")
            battle.pendingPlayerSwitch = "faint"
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
