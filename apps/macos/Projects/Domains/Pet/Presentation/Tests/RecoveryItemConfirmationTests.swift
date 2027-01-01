import AppKit
import CoreText
import Observation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class RecoveryConfirmationResources: NSObject {}

/// Offscreen capture of the YES/NO question before a recovery item is used (spec 2026-11-23).
@MainActor
struct RecoveryItemConfirmationTests {
    @Test func ppTargetFollowsTheSelectedMoveAcrossDisplayUpdates() throws {
        var pet = try HGSSBattleFixture.pokemon("Ivysaur", level: 29, moves: ["Tackle", "Growl"])
        let target = RecoveryItemTarget(id: pet.id, slot: 1, move: pet.moves[1])
        pet.moves[1].pp = 1
        #expect(target.matches(pet))
        pet.moves.swapAt(0, 1)
        #expect(!target.matches(pet))
        pet.moves.removeLast()
        #expect(!target.matches(pet))
    }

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
            sprite: { _ in Color.clear }, onBack: {}, onUse: { _, _ in }, pending: .init(id: party[0].id))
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

    /// Report 2026-12-12 (macOS 14): with a Revive the cursor stayed on the healthy lead, whose card is dimmed with it,
    /// so no target looked selected. It moves to the first Pokémon the item can be used on.
    @Test func cursorStartsOnAPokemonTheItemCanBeUsedOn() async throws {
        var party = [try HGSSBattleFixture.pokemon("Ivysaur", level: 29, moves: ["Vine Whip"]),
                     try HGSSBattleFixture.pokemon("Gyarados", level: 33, moves: ["Bite"])]
        party[1].hp = 0
        let store = try FakeRecoveryStore(party: party, item: .revive)
        var selected: UUID? = party[0].id
        let binding = Binding(get: { selected }, set: { selected = $0 })
        let host = NSHostingView(rootView: RecoveryItemPanel(store: store, item: .revive, selectedPokemonID: binding,
            sprite: { _ in Color.clear }, onBack: {}, onUse: { _, _ in }))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        // Await rather than spin the run loop: macOS 14 runs the panel's `.task` only when the main actor is free.
        try await Task.sleep(for: .milliseconds(400))
        #expect(selected == party[1].id)
    }

    /// Report 2026-11-24: after a Paralyze Heal the party screen asked "Use on which Pokémon?" again with none left.
    @Test func fieldStatusCureShowsTheResultThenReturnsToTheBag() async throws {
        var party = [try HGSSBattleFixture.pokemon("Gyarados", level: 33, moves: ["Bite"])]
        party[0].status = .paralysis
        let store = try FakeRecoveryStore(party: party, item: .paralyzeHeal)
        var uses = 0, returns = 0
        let view = RecoveryItemPanel(store: store, item: .paralyzeHeal, selectedPokemonID: .constant(party[0].id),
            sprite: { _ in Color.clear }, onBack: { returns += 1 }, onUse: { id, _ in
                uses += 1
                store.recoveryMessage = "used"
                store.game = store.game.curing(id)
            }, pending: .init(id: party[0].id))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func settle() async throws { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(300)) }
        func pressEnter() async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            try await settle()
        }
        try await settle()
        try await pressEnter() // YES
        #expect(uses == 1 && returns == 0)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let pixels = PixelMeasure(try #require(bitmap.cgImage))
        // The former Back button sits in the right half. The result window is white here.
        let fill = try #require(pixels.color(x: pixels.width * 9 / 10, y: pixels.height * 9 / 10))
        #expect(min(fill.redComponent, fill.greenComponent, fill.blueComponent) > 0.95)
        try await pressEnter() // Dismiss the result message.
        #expect(uses == 1 && returns == 1)
    }

    @Test(arguments: [false, true])
    func etherConsumesOnlyOnFinalInputForTheOriginalMove(replaced: Bool) async throws {
        var pet = try HGSSBattleFixture.pokemon("Ivysaur", level: 29, moves: ["Tackle", "Growl"])
        pet.moves[0].pp = pet.moves[0].maxPP - 2
        let store = try FakeRecoveryStore(party: [pet], item: .ether)
        var uses = 0
        let target = RecoveryItemTarget(id: pet.id, slot: 0, move: pet.moves[0])
        let view = RecoveryItemPanel(store: store, item: .ether, selectedPokemonID: .constant(pet.id),
            sprite: { _ in Color.clear }, onBack: {}, onUse: { id, slot in
                #expect(id == pet.id && slot == 0)
                uses += 1
            }, pending: target)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func enter() throws {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(key, in: window))
        }
        try await Task.sleep(for: .milliseconds(300))
        try enter()
        try await Task.sleep(for: .milliseconds(300))
        #expect(uses == 0)
        if replaced {
            pet.moves.swapAt(0, 1)
            store.game = try FakeRecoveryStore(party: [pet], item: .ether).game
        }
        try enter()
        #expect(uses == (replaced ? 0 : 1))
    }

    /// BattlePartyTask_UseRestorationItem: in battle the card's HP rises one a frame under the result line, and the
    /// item is used only on the next input (spec 2026-12-04-battle-party-hp-restore).
    @Test func battlePotionFillsTheCardBeforeTheNextInputUsesIt() async throws {
        var pet = try HGSSBattleFixture.pokemon("Gyarados", level: 33, moves: ["Bite"])
        pet.hp = pet.maxHP - 20
        let store = try FakeRecoveryStore(party: [pet], item: .potion,
            battle: HGSSBattleFixture.pokemon("Rattata", level: 5, moves: ["Tackle"]))
        var uses = 0
        var risen: [Int] = []
        let bundle = Bundle(for: RecoveryConfirmationResources.self)
        let view = RecoveryItemPanel(store: store, item: .potion, selectedPokemonID: .constant(pet.id),
            sprite: { _ in Color.clear }, onBack: {}, onUse: { id, slot in
                #expect(id == pet.id && slot == nil)
                uses += 1
            }, onRisingHP: { id, hp in
                #expect(id == pet.id)
                if let hp { risen.append(hp) }
            }, pending: .init(id: pet.id))
            .frame(width: 512, height: 384).background(HGSS.aqua).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func enter() throws {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(key, in: window))
        }
        try await Task.sleep(for: .milliseconds(300))
        try enter() // YES
        try await Task.sleep(for: .milliseconds(100))
        #expect(uses == 0)
        try enter() // Ignored while the HP is still rising.
        try await Task.sleep(for: .milliseconds(600)) // 20 HP at one a frame.
        #expect(uses == 0)
        // 2026-12-20 user decision: the battle bar above rises with the card, one HP a frame, not after the input.
        #expect(risen.first == pet.maxHP - 19 && risen.last == pet.maxHP && risen.count == 20)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("recovery-item-battle-hp.png"))
        // The rise sleeps a frame per HP, which a loaded machine stretches past any fixed wait: inputs during it are
        // ignored, so press until the one after it uses the item.
        for _ in 0..<100 where uses == 0 {
            try enter() // Dismiss the result line.
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(uses == 1)
    }

    /// 0.3.7 report 2026-12-07: tokens arriving while the card's HP rose changed the party, so the field count-up
    /// ran too. The card fell back to the saved HP and the result line became the last battle's leftover line
    /// ("야생 두두의 더블어택!") until the next input used the item. The report came with a double click on YES, which
    /// must also leave the same result line waiting for the next input.
    @Test(.serialized, arguments: [InventoryItem.potion, .ether, .maxEther])
    func recoveryPreviewSurvivesPartyChangesAndDoubleClicks(item: InventoryItem) async throws {
        var pet = try HGSSBattleFixture.pokemon("Gyarados", level: 33, moves: ["Bite"])
        let fieldPP = item.ppRestoreAmount != nil
        if fieldPP { pet.moves[0].pp = 1 } else { pet.hp = pet.maxHP - 20 }
        let target = fieldPP ? RecoveryItemTarget(id: pet.id, slot: 0, move: pet.moves[0]) : RecoveryItemTarget(id: pet.id)
        let bundle = Bundle(for: RecoveryConfirmationResources.self)
        func resultScreen(changingThePartyMidway: Bool = false, doubleClickingYes: Bool = false) async throws -> (Data, uses: Int) {
            let store = try FakeRecoveryStore(party: [pet], item: item,
                battle: fieldPP ? nil : HGSSBattleFixture.pokemon("Rattata", level: 5, moves: ["Tackle"]))
            store.recoveryMessage = "야생 두두의 더블어택!\n급소에 맞았다!"
            var uses = 0
            let view = RecoveryItemPanel(store: store, item: item, selectedPokemonID: .constant(pet.id),
                sprite: { _ in Color.clear }, onBack: {}, onUse: { _, _ in uses += 1 }, pending: target)
                .frame(width: 512, height: 384).background(HGSS.aqua).environment(\.hgssAssetBundle, bundle)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            if doubleClickingYes { window.orderFrontRegardless() }
            try await Task.sleep(for: .milliseconds(300))
            if doubleClickingYes {
                // YES (예) in the window over the lower-right cards, see recovery-item-confirmation.png.
                for (type, count) in [(NSEvent.EventType.leftMouseDown, 1), (.leftMouseUp, 1), (.leftMouseDown, 2), (.leftMouseUp, 2)] {
                    window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 407, y: 172), modifierFlags: [],
                        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)))
                    try await Task.sleep(for: .milliseconds(40))
                }
            } else {
                let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
                #expect(GameKeyboardRouter.shared.route(key, in: window)) // YES
            }
            try await Task.sleep(for: .milliseconds(120))
            // Token experience for the lead: the party changes, its HP does not.
            if changingThePartyMidway { store.game = store.game.gainingExperience(pet.id) }
            try await Task.sleep(for: .milliseconds(1_200))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let pixels = try #require(bitmap.representation(using: .png, properties: [:]))
            if fieldPP && changingThePartyMidway {
                // Also refresh while the result waits for input. The saved PP is still 1.
                store.game = store.game.gainingExperience(pet.id)
                try await Task.sleep(for: .milliseconds(800))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                #expect(bitmap.representation(using: .png, properties: [:]) == pixels)
                #expect(store.game.pokemon.first?.moves.first?.pp == 1)
            }
            return (pixels, uses)
        }
        let steady = try await resultScreen()
        let changed = try await resultScreen(changingThePartyMidway: true)
        let doubleClicked = try await resultScreen(doubleClickingYes: true)
        #expect(steady.uses == 0 && changed.uses == 0 && doubleClicked.uses == 0)
        #expect(changed.0 == steady.0)
        #expect(doubleClicked.0 == steady.0)
    }

    /// QA 2026-11-26: clicking a usable move right after "It won't have any effect." opened YES/NO
    /// while the prompt bar still showed the no-effect line instead of the question.
    @Test func confirmationReplacesTheNoEffectLine() async throws {
        let party = [try HGSSBattleFixture.pokemon("Ivysaur", level: 29, moves: ["Tackle", "Growl"])]
        let store = try FakeRecoveryStore(party: party, item: .ether, moves: [
            RecoveryMoveOption(slot: 0, name: "Tackle", pp: 20, maxPP: 35, canUse: true, reason: nil),
            RecoveryMoveOption(slot: 1, name: "Growl", pp: 40, maxPP: 40, canUse: false, reason: "FULL_PP"),
        ])
        func show(pending: RecoveryItemTarget?) async throws -> (NSHostingView<RecoveryItemPanel<Color>>, NSWindow) {
            let host = NSHostingView(rootView: RecoveryItemPanel(store: store, item: .ether, selectedPokemonID: .constant(party[0].id),
                sprite: { _ in Color.clear }, onBack: {}, onUse: { _, _ in }, pending: pending))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            try await settle(host)
            return (host, window)
        }
        func settle(_ host: NSView) async throws { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(300)) }
        /// The YES/NO window and the prompt bar below the party.
        func lowerHalf(_ host: NSView) throws -> Data {
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let image = try #require(bitmap.cgImage?.cropping(to: CGRect(x: 0, y: bitmap.pixelsHigh / 2, width: bitmap.pixelsWide, height: bitmap.pixelsHigh / 2)))
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        let (host, window) = try await show(pending: nil)
        defer { window.close() }
        for keyCode: UInt16 in [36, 125, 36] { // Choose the Pokémon, down to Growl, choose it: full PP, no effect.
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            try await settle(host)
        }
        // A mouse click on Tackle (top of the move window) skips the key that would clear the line.
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 384, y: 225), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(host)
        let (expected, expectedWindow) = try await show(pending: .init(id: party[0].id, slot: 0, move: party[0].moves[0]))
        defer { expectedWindow.close() }
        #expect(try lowerHalf(host) == lowerHalf(expected))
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

    /// A few tokens' experience within the same level: nothing on the party card changes.
    func gainingExperience(_ id: UUID) -> TrainerGame {
        var party = pokemon
        for index in party.indices where party[index].id == id { _ = party[index].progression.applyTokenDelta(50) }
        var json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as! [String: Any]
        json["pokemon"] = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        return try! JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}

@Observable
final class FakeRecoveryStore: TokenUsageViewState {
    var game: TrainerGame
    let recoveryOptions: RecoveryItemOptions?
    var recoveryMessage: String?
    init(party: [GamePokemon], item: InventoryItem, moves: [RecoveryMoveOption] = [], encounter: GamePokemon? = nil,
         battle opponent: GamePokemon? = nil) throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TrainerGame())) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: [item: 1])))
        if let opponent {
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(BattleState(wild: opponent, log: "")))
        }
        if let encounter {
            json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: encounter, createdAt: Date(timeIntervalSince1970: 1_000))))
        }
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        recoveryOptions = RecoveryItemOptions(item: item.rawValue, saveVersion: 0,
            targets: party.map { RecoveryTargetOption(pokemonId: $0.id, canUse: $0.hp < $0.maxHP || $0.status != nil, reason: nil, moves: moves) })
    }
    var localBattleSteps: [LocalBattleStep] = []
    var online: (any OnlineViewState)? { nil }
    var tradeCenter: TradeCenter?
    func advanceLocalBattleDialogue() { if !localBattleSteps.isEmpty { localBattleSteps.removeFirst() } }
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func exportLocalSave() {}
    func retryLocalSave() {}
    private(set) var resetCount = 0
    func resetLocalAdventure() { resetCount += 1 }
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
    var gameCommandInFlight = false
    var isLoadingRecoveryOptions: Bool { false }
    var gymEntranceOpponentID: UUID?
    var acknowledgedEntrances: [UUID] = []
    func acknowledgeGymEntrance(_ id: UUID) {
        acknowledgedEntrances.append(id)
        if gymEntranceOpponentID == id { gymEntranceOpponentID = nil }
    }
    var battleFeedback: String? { nil }
    func dismissBattleFeedback() {}
    func refreshLearnedMoves() {}
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool { false }
    func useEvolutionStone(_ item: InventoryItem, pokemonID: UUID, expecting targetID: Int) -> Bool { false }
    func relearnMove(_ moveID: Int, pokemonID: UUID, replacing slot: Int) -> Bool { false }
    func resolveRosterRelease(releasing id: UUID) {}
    func prepareStarter(_ species: String) async {}
    func claimRedReward(_ species: String) -> RedRewardClaim? { nil }
    func chooseStarter(_ species: String) {}
    func chooseActive(_ id: UUID) { game.chooseActive(id) }
    func swapPokemon(_ first: UUID, _ second: UUID) {}
    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection? { nil }
    func changeHeldItem(_ change: (inout TrainerGame) -> HeldItemRejection?) -> HeldItemRejection? { change(&game) }
    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection? { nil }
    func dismissNicknameOffer() {}
    var startedBattles = 0
    var onStartBattle: (() async -> Void)?
    func startBattle() async { startedBattles += 1; await onStartBattle?() }
    var loungeChoices: [Bool] = []
    func recordLoungeChoice(enabled: Bool) { loungeChoices.append(enabled) }
    var loungeVisits = 0
    func recordLoungeVisit() { loungeVisits += 1 }
    var petMenuUses: [String] = []
    func recordPetMenu(item: String, from: String) { petMenuUses.append("\(item)/\(from)") }
    var startedGyms: [GymBadge] = []
    func startGym(_ badge: GymBadge) { startedGyms.append(badge) }
    func rematchGym(_ badge: GymBadge) {}
    func startJohtoBattle(_ command: GameCommand) {}
    func startTrainerBattle(_ trainer: SpecialTrainer) {}
    func switchGym(to id: UUID) {}
    func forfeitGym() {}
    var runs = 0
    func runAway() { runs += 1 }
    var usedMoves: [Int] = []
    func useMove(at slot: Int) { usedMoves.append(slot) }
    func resolveVictory(capture: Bool) {}
    func takeEvolutionStoneShopNotice() -> String? { nil }
    func purchase(_ item: InventoryItem, quantity: Int) {}
    func useItem(_ item: InventoryItem, moveSlot: Int?) {}
    var onUseItem: ((InventoryItem, UUID) -> Void)?
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) { onUseItem?(item, pokemonID) }
    func loadRecoveryOptions(for item: InventoryItem) async {}
    func throwBall(_ ball: InventoryItem) {}
    func usePotion() {}
    func useEther() {}
    var onHeal: (() -> CenterHealOutcome)?
    func healAtCenter() -> CenterHealOutcome { onHeal?() ?? .notReady }
    func receiveEgg() -> Bool { false }
    var hatchRequests = 0
    func hatchEgg() -> GamePokemon? { hatchRequests += 1; return nil }
    func exchangeBattlePoints(for item: InventoryItem, quantity: Int) -> Bool { false }
    func vend(_ item: InventoryItem) -> VendingOutcome { .notSaved }
    func acceptPendingEvolution(of pokemonID: UUID) {}
    func cancelPendingEvolution(of pokemonID: UUID) {}
    func recordDisplay(_ display: AnalyticsDisplay) {}
}
