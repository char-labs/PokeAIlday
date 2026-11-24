import AppKit
import CoreText
import Observation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class RecoveryConfirmationResources: NSObject {}

/// Offscreen capture of the YES/NO question before a recovery item is used (spec 2026-11-23).
@MainActor
struct RecoveryItemConfirmationTests {
    @Test func partyScreenAsksBeforeUsingTheItem() throws {
        let bundle = Bundle(for: RecoveryConfirmationResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        var party = [
            try HGSSBattleFixture.pokemon("Gyarados", level: 33, moves: ["Bite"]),
            try HGSSBattleFixture.pokemon("Kadabra", level: 28, moves: ["Confusion"]),
            try HGSSBattleFixture.pokemon("Ivysaur", level: 29, moves: ["Vine Whip"]),
            try HGSSBattleFixture.pokemon("Pidgeotto", level: 24, moves: ["Gust"]),
        ]
        party[0].hp = 41
        let store = try FakeRecoveryStore(party: party, item: .superPotion)
        let view = RecoveryItemPanel(store: store, item: .superPotion, selectedPokemonID: .constant(party[0].id),
            sprite: { _ in Color.clear }, onBack: {}, onUse: { _, _ in }, pending: (party[0].id, nil))
            .frame(width: 512, height: 384).background(HGSS.aqua)
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 512, height: 384)
        // Let `.task` fill the displayed party before capturing.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: directory.appendingPathComponent("recovery-item-confirmation.png"))
    }

    /// Report 2026-11-24: after a Paralyze Heal the party screen asked "Use on which Pokémon?" again with none left.
    @Test func fieldStatusCureShowsTheResultThenReturnsToTheBag() throws {
        var party = [try HGSSBattleFixture.pokemon("Gyarados", level: 33, moves: ["Bite"])]
        party[0].status = .paralysis
        let store = try FakeRecoveryStore(party: party, item: .paralyzeHeal)
        var uses = 0, returns = 0
        let view = RecoveryItemPanel(store: store, item: .paralyzeHeal, selectedPokemonID: .constant(party[0].id),
            sprite: { _ in Color.clear }, onBack: { returns += 1 }, onUse: { id, _ in
                uses += 1
                store.recoveryMessage = "used"
                store.game = store.game.curing(id)
            }, pending: (party[0].id, nil))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }
        func pressEnter() throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            settle()
        }
        settle()
        try pressEnter() // YES
        #expect(uses == 1 && returns == 0)
        try pressEnter() // Dismiss the result message.
        #expect(uses == 1 && returns == 1)
    }
}

private extension TrainerGame {
    func curing(_ id: UUID) -> TrainerGame {
        var party = pokemon
        for index in party.indices where party[index].id == id { party[index].status = nil }
        var json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as! [String: Any]
        json["pokemon"] = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        return try! JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}

@Observable
private final class FakeRecoveryStore: TokenUsageViewState {
    var game: TrainerGame
    let recoveryOptions: RecoveryItemOptions?
    var recoveryMessage: String?
    init(party: [GamePokemon], item: InventoryItem) throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TrainerGame())) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        recoveryOptions = RecoveryItemOptions(item: item.rawValue, saveVersion: 0,
            targets: party.map { RecoveryTargetOption(pokemonId: $0.id, canUse: $0.hp < $0.maxHP || $0.status != nil, reason: nil, moves: []) })
    }
    var localBattleSteps: [LocalBattleStep] { [] }
    var online: (any OnlineViewState)? { nil }
    var tradeCenter: TradeCenter? { nil }
    func advanceLocalBattleDialogue() {}
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func exportLocalSave() {}
    func retryLocalSave() {}
    func importLocalSave() {}
    var notificationStatus: String { "" }
    var notificationRoute: GameNotificationRoute? { nil }
    func consumeNotificationRoute() {}
    var notificationMessage: String? { nil }
    func refreshNotificationPermission(request: Bool) async {}
    func openNotificationSettings() {}
    var syncStatus: String? { nil }
    var connectionIssue: String? { nil }
    var canChooseStarter: Bool { false }
    var savedAdventureUnreadable: Bool { false }
    var firstPokemonGuide: String? { nil }
    func dismissFirstPokemonGuide() {}
    func dismissConnectionIssue() {}
    var rosterMaximumPokemonCount: Int { 6 }
    var isAgentActive: Bool { false }
    var accountMessage: String? { nil }
    var serverStoreOffers: [StoreOffer] { [] }
    var gameCommandInFlight: Bool { false }
    var isLoadingRecoveryOptions: Bool { false }
    var gymEntranceOpponentID: UUID? { nil }
    func acknowledgeGymEntrance(_ id: UUID) {}
    var battleFeedback: String? { nil }
    func refreshLearnedMoves() {}
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool { false }
    func useEvolutionStone(_ item: InventoryItem, pokemonID: UUID, expecting targetID: Int) -> Bool { false }
    func resolveRosterRelease(releasing id: UUID) {}
    func prepareStarter(_ species: String) async {}
    func chooseStarter(_ species: String) {}
    func chooseActive(_ id: UUID) {}
    func swapPokemon(_ first: UUID, _ second: UUID) {}
    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection? { nil }
    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection? { nil }
    func dismissNicknameOffer() {}
    func startBattle() {}
    func startGym(_ badge: GymBadge) {}
    func rematchGym(_ badge: GymBadge) {}
    func startTrainerBattle(_ trainer: SpecialTrainer) {}
    func switchGym(to id: UUID) {}
    func forfeitGym() {}
    func runAway() {}
    func useMove(at slot: Int) {}
    func resolveVictory(capture: Bool) {}
    func takeEvolutionStoneShopNotice() -> String? { nil }
    func purchase(_ item: InventoryItem, quantity: Int) {}
    func useItem(_ item: InventoryItem, moveSlot: Int?) {}
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) {}
    func loadRecoveryOptions(for item: InventoryItem) async {}
    func throwBall(_ ball: InventoryItem) {}
    func usePotion() {}
    func useEther() {}
    func freeRest() {}
    func acceptPendingEvolution(of pokemonID: UUID) {}
    func cancelPendingEvolution(of pokemonID: UUID) {}
    func recordDisplay(_ display: AnalyticsDisplay) {}
}
