import AppKit
import CoreText
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Two links wired to each other in memory, so a whole trade runs without a network.
@MainActor
final class PairedTradeLink: TradeLink {
    var onPeers: (([TradeTrainer]) -> Void)?
    var onMessage: ((TradeMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    var onStatus: ((TradeLinkStatus) -> Void)?
    /// Lines this side loses on the way out, as a network would.
    var drops: (TradeMessage) -> Bool = { _ in false }
    weak var other: PairedTradeLink?
    private(set) var trainer: TradeTrainer?
    private var connected = false

    func start(as trainer: TradeTrainer) {
        self.trainer = trainer
        announce(); other?.announce()
    }
    func stop() { disconnect(); trainer = nil; other?.announce() }
    func connect(to peer: TradeTrainer) { connected = true; other?.connected = true }
    func send(_ message: TradeMessage) { if connected, !drops(message) { other?.onMessage?(message) } }
    func disconnect() {
        guard connected else { return }
        connected = false
        if other?.connected == true { other?.connected = false; other?.onDisconnect?() }
    }
    private func announce() { onPeers?([other?.trainer].compactMap { $0 }) }
}

@MainActor
struct TradeCenterTests {
    @MainActor final class Player {
        var game: TrainerGame
        var savesFail = false
        let link = PairedTradeLink()
        var timing = TradeCenter.Timing()
        var notices: [String] = []
        lazy var center: TradeCenter = {
            let center = TradeCenter(link: link, timing: timing, game: { [unowned self] in self.game }, apply: { [unowned self] _, change in
                guard !self.savesFail else { return false }
                change(&self.game)
                return true
            })
            center.onAttention = { [unowned self] _, text in self.notices.append(text) }
            return center
        }()
        init(_ name: String, starter: String, seed: UInt64) {
            game = TrainerGame()
            game.setTrainer(name: name, appearance: .male)
            game.chooseLocalStarter(starter, seed: seed)
        }
    }

    private func pair(timing: TradeCenter.Timing = .init()) -> (Player, Player) {
        let gold = Player("Gold", starter: "Squirtle", seed: 1), lyra = Player("Lyra", starter: "Charmander", seed: 2)
        gold.timing = timing; lyra.timing = timing
        gold.link.other = lyra.link; lyra.link.other = gold.link
        gold.center.open(); lyra.center.open()
        return (gold, lyra)
    }

    @Test func blockListKeyboardRequiresConfirmationAndReachesOfflineCards() throws {
        let ids = (0..<TrainerGame.blockedTraderLimit).map { _ in UUID() }
        var changes: [UUID] = []
        let panel = NearbyBlockPanel(nearby: [], blocked: ids, incoming: nil, save: { id, blocked in
            if !blocked { changes.append(id) }
            return true
        }, onBack: {}).environment(\.hgssAssetBundle, Bundle(for: PairedTradeLink.self))
        try withKeyboard(panel) { press in
            try press(126) // Wrap to the last card.
            try press(36)
            try press(36) // No is selected by default.
            #expect(changes.isEmpty)
            try press(36)
            try press(126)
            try press(36)
            #expect(changes == [ids[0]])
        }
    }

    @Test func secondPageKeepsSelectedCardWhenListChangesBeforeEnter() throws {
        let gold = Player("Gold", starter: "Squirtle", seed: 1)
        gold.center.open()
        let cards = try (1...4).map { index in
            let player = Player("P\(index)", starter: "Charmander", seed: UInt64(index))
            return try #require(player.game.tradeTrainer)
        }
        gold.link.onPeers?(cards)
        let screen = HGSSTradeScreen(center: gold.center, game: gold.game, icon: { _, _ in AnyView(EmptyView()) },
                                     sprite: { _ in nil }, onClose: {})
            .environment(\.hgssAssetBundle, Bundle(for: PairedTradeLink.self))
        try withKeyboard(screen) { press in
            try press(124)
            gold.link.onPeers?(Array(cards.reversed()))
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            try press(36)
            #expect(gold.center.session?.peer.id == cards[3].id)
        }
    }

    private func withKeyboard(_ panel: some View, perform: ((UInt16) throws -> Void) throws -> Void) throws {
        let host = NSHostingView(rootView: panel)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        }
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            settle()
        }
        settle()
        try perform(press)
    }

    @Test func manualBlockSurvivesReloadAndCanBeRemovedOffline() throws {
        let (gold, lyra) = pair()
        let peer = try #require(gold.game.tradeTrainer)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.savesFail = true
        #expect(!lyra.center.setBlocked(peer.id, true))
        #expect(lyra.center.session?.phase == .incoming)
        lyra.savesFail = false
        #expect(lyra.center.setBlocked(peer.id, true))
        #expect(gold.center.session?.phase == .ended(.unavailable(.unavailable)))
        #expect(lyra.center.session == nil)
        lyra.center.dismissEnding()
        lyra.game = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(lyra.game))
        #expect(lyra.game.isBlocked(peer.id) && lyra.center.peers.isEmpty)
        #expect(lyra.game.blockedTrainerNames[peer.id] == peer.name)
        lyra.link.onMessage?(.request(peer, session: UUID()))
        #expect(lyra.center.session == nil)
        gold.center.close()
        #expect(NearbyBlockPanel.cards(nearby: lyra.center.nearby, blocked: lyra.game.blockedTraders) == [peer.id])
        #expect(lyra.center.setBlocked(peer.id, false))
        #expect(lyra.game.blockedTraders.isEmpty && lyra.game.blockedTrainerNames.isEmpty)
    }

    @Test func manualBlockNeverEvictsAnExistingCard() throws {
        let (gold, lyra) = pair()
        let id = try #require(gold.game.tradeTrainer).id
        for _ in 0..<TrainerGame.blockedTraderLimit { lyra.game.blockTrader(UUID()) }
        let saved = lyra.game.blockedTraders
        #expect(!lyra.center.setBlocked(id, true))
        #expect(lyra.game.blockedTraders == saved)
        #expect(NearbyBlockPanel.cards(nearby: lyra.center.nearby, blocked: saved).count == saved.count + 1)
    }

    @Test func stablePagesReachEveryCardAndNeverSelectAnotherOnDeparture() {
        let ids = (0..<8).map { _ in UUID() }
        #expect(NearbyPage(count: 8, cursor: 0).next(1) == 3)
        #expect(NearbyPage(count: 8, cursor: 5).next(1) == 7)
        #expect(NearbyPage(count: 8, cursor: 6).next(1) == 0)
        #expect(NearbyPage.relocated(2, from: ids, to: [UUID()] + ids) == 3)
        let left = ids.filter { $0 != ids[2] }
        #expect(NearbyPage.relocated(2, from: ids, to: left) == left.count)
    }

    @Test func preferencesPersistAndAutomaticRepliesDoNotClaimManualRefusal() throws {
        let suite = "nearby-choices-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = NearbyPreferences(defaults: defaults)
        #expect(preferences.visible && preferences.trades && preferences.battles)
        preferences.trades = false
        let reloaded = NearbyPreferences(defaults: defaults)
        #expect(!reloaded.trades && reloaded.battles && reloaded.visible)
        let (gold, lyra) = pair()
        lyra.center.preferences = reloaded
        let peer = try #require(lyra.game.tradeTrainer)
        gold.center.request(peer)
        #expect(gold.center.session?.phase == .ended(.unavailable(.unavailable)))
        #expect(lyra.center.session == nil && lyra.notices.isEmpty)
        gold.center.dismissEnding()
        reloaded.trades = true
        reloaded.visible = false
        gold.center.request(peer)
        #expect(gold.center.session?.phase == .ended(.unavailable(.unavailable)))
        #expect(!NearbyPreferences(defaults: defaults).visible)
    }

    @Test func pendingTradeAndBattleExcludeEachOtherForBothDirections() throws {
        let (gold, lyra) = pair()
        let (a, b) = LinkBattleCenterTests.pair()
        gold.center.otherBusy = { b.center.session != nil }
        b.center.otherBusy = { gold.center.needsScreen }
        let peer = try #require(lyra.game.tradeTrainer)
        a.center.request(b.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        gold.center.request(peer)
        #expect(gold.center.session == nil && lyra.center.session == nil)
        lyra.center.request(try #require(gold.game.tradeTrainer))
        #expect(lyra.center.session?.phase == .ended(.unavailable(.busy)))
        b.center.answer(false)
        PairedBattleLink.flush()
        lyra.center.dismissEnding()
        gold.center.request(peer)
        a.center.dismissEnding()
        b.center.request(a.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(gold.center.session?.phase == .requesting && b.center.session == nil)
    }

    @Test func replyDoesNotBlockNextInvitationAndDisablingEndsPendingRequest() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.decline()
        #expect(!gold.center.blocksNewRequest)
        lyra.center.request(try #require(gold.game.tradeTrainer))
        #expect(gold.center.session?.phase == .incoming && gold.center.blocksNewRequest)
        gold.center.preferences.trades = false
        gold.center.refreshAdvertising()
        #expect(gold.center.session == nil)
        #expect(lyra.center.session?.phase == .ended(.unavailable(.unavailable)))
    }

    @Test func invitationCleanupRunsOnceOnCancellation() throws {
        let (gold, lyra) = pair()
        var ended: [UUID] = []
        lyra.center.onInvitationEnd = { ended.append($0) }
        gold.center.request(try #require(lyra.game.tradeTrainer))
        let id = try #require(gold.center.session?.id)
        gold.center.cancel()
        lyra.center.dismissEnding()
        #expect(ended == [id])
    }

    @Test func invitationCooldownAppliesAcrossPeersAndExpires() {
        let limit = NearbyInvitationLimit(), now = ContinuousClock.now
        let a = UUID(), b = UUID()
        #expect(limit.admit(a, now: now))
        #expect(!limit.admit(b, now: now + .seconds(4)))
        #expect(limit.admit(b, now: now + .seconds(5)))
        #expect(!limit.admit(a, now: now + .seconds(29)))
        #expect(limit.admit(a, now: now + .seconds(30)))
    }

    @Test func unansweredBackgroundTradeExpiresEvenIfSenderStaysSilent() async throws {
        var timing = TradeCenter.Timing()
        timing.answer = .milliseconds(30)
        let (_, lyra) = pair(timing: timing)
        lyra.center.close()
        lyra.center.listenForInvitations { _ in true }
        let peer = try #require(Player("Gold", starter: "Squirtle", seed: 1).game.tradeTrainer)
        lyra.link.onMessage?(.request(peer, session: UUID()))
        #expect(lyra.center.session?.phase == .incoming)
        try await Task.sleep(for: .milliseconds(150))
        #expect(lyra.center.session == nil && lyra.notices.count == 1)
    }

    @Test func backgroundTradeOpensForDecisionAndRejectsRepeat() throws {
        let (gold, lyra) = pair()
        let limit = NearbyInvitationLimit()
        lyra.center.close()
        var now = ContinuousClock.now
        lyra.center.listenForInvitations { limit.admit($0, now: now) }
        let peer = try #require(gold.center.peers.first)
        gold.center.request(peer)
        #expect(!lyra.center.isOpen && lyra.notices.count == 1)
        lyra.center.open()
        #expect(lyra.center.session?.phase == .incoming)
        lyra.center.decline()
        #expect(lyra.center.session == nil)
        lyra.center.close()
        gold.center.dismissEnding()
        gold.center.request(peer)
        #expect(lyra.center.session == nil && lyra.notices.count == 1)
        #expect(gold.center.session?.phase == .ended(.unavailable(.retryLater)))
        gold.center.dismissEnding()
        now += .seconds(30)
        gold.center.request(peer)
        #expect(lyra.center.session?.phase == .incoming && lyra.notices.count == 2)
        let sender = try #require(gold.game.tradeTrainer)
        #expect(!lyra.game.isBlocked(sender.id))
    }

    @Test func twoTrainersFindEachOtherAndSwapWhileAWildPokemonWaits() throws {
        let (gold, lyra) = pair()
        for _ in 0..<10 { gold.game.applyDesktopEncounterActivity(seconds: 30) }
        let encounter = try #require(gold.game.pendingEncounter)
        let lyraCard = try #require(lyra.game.tradeTrainer)
        #expect(gold.center.peers == [lyraCard])
        #expect(lyra.center.peers.map(\.name) == ["Gold"])
        let squirtle = try #require(gold.game.active), charmander = try #require(lyra.game.active)

        gold.center.request(lyraCard)
        #expect(gold.center.session?.phase == .requesting && lyra.center.session?.phase == .incoming)
        #expect(lyra.center.session?.peer.name == "Gold")
        lyra.center.accept()
        #expect(gold.center.offer(squirtle.id) == nil)
        #expect(lyra.center.offer(charmander.id) == nil)
        gold.center.confirm()
        #expect(gold.game.pokemon == [squirtle])
        lyra.center.confirm()

        // A traded Pokémon returns to its species' base friendship; Squirtle had gained 1 from Gold's full gauge.
        #expect(squirtle.progression.currentFriendship == 71 && lyra.game.pokemon.first?.progression.currentFriendship == 70)
        var received = squirtle
        if let arrived = lyra.game.pokemon.first { received.progression = arrived.progression }
        #expect(gold.game.pokemon == [charmander] && lyra.game.pokemon == [received])
        #expect(gold.game.pendingEncounter == encounter)
        #expect(gold.center.completed?.received == charmander && gold.center.completed?.given == squirtle)
        #expect(lyra.center.completed?.peer.name == "Gold")
        gold.center.finishTrade(); lyra.center.finishTrade()
        #expect(gold.center.session == nil && lyra.center.completed == nil)
    }

    @Test func aBattlingTrainerCannotStartOrReceiveATrade() throws {
        let (gold, lyra) = pair()
        gold.game.performLocalCommand(.startGym(.boulder), seed: 1)
        #expect(gold.game.tradeBlock == .battleInProgress)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        #expect(gold.center.session == nil && lyra.center.session == nil)
        lyra.center.request(try #require(gold.game.tradeTrainer))
        #expect(gold.center.session == nil && lyra.center.session?.phase == .ended(.unavailable(.busy)))
    }

    @Test func discoverySkipsMyIDButKeepsAnotherTrainerWithMyName() throws {
        let (gold, lyra) = pair()
        let me = try #require(gold.game.tradeTrainer)
        let namesake = try #require(Player(me.name, starter: "Charmander", seed: 1).game.tradeTrainer)
        gold.link.onPeers?([me, namesake])
        #expect(gold.center.peers == [namesake])
        gold.center.request(me)
        #expect(gold.center.session == nil && lyra.center.session == nil)
        gold.link.onMessage?(.request(me, session: UUID()))
        #expect(gold.center.session == nil)
        gold.center.close()
        gold.link.onPeers?([me, namesake])
        #expect(gold.center.nearby.isEmpty)
    }

    @Test func cursorPreviewsAreTemporaryAndSeparateFromOffersAndConfirmation() throws {
        let (gold, lyra) = pair()
        let squirtle = try #require(gold.game.activeID), charmander = try #require(lyra.game.activeID)
        let before = (gold.game, lyra.game)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        gold.center.previewFocus(on: squirtle)
        #expect(lyra.center.session?.theirFocusPreview == nil)
        lyra.center.accept()

        var previews: [TradeMessage] = []
        gold.link.drops = { message in
            if case .focus = message { previews.append(message) }
            return false
        }
        lyra.center.setHidden(true)
        gold.center.previewFocus(on: squirtle)
        gold.center.previewFocus(on: squirtle)
        #expect(previews == [.focus(dexNumber: 7)])
        #expect(lyra.center.session?.theirFocusPreview?.name == "Squirtle")
        #expect(lyra.center.session?.theirOffer == nil && lyra.notices.isEmpty)
        #expect(gold.center.completed == nil && gold.center.session?.iConfirmed == false)
        gold.link.send(.focus(dexNumber: Int.max))
        #expect(lyra.center.session?.theirFocusPreview?.name == "Squirtle")
        gold.center.previewFocus(on: nil)
        #expect(lyra.center.session?.theirFocusPreview == nil)

        lyra.center.setHidden(false)
        lyra.center.previewFocus(on: charmander)
        #expect(gold.center.session?.theirFocusPreview?.name == "Charmander")
        lyra.center.setHidden(true)
        #expect(gold.center.session?.theirFocusPreview == nil)
        lyra.center.previewFocus(on: charmander)
        #expect(gold.center.session?.theirFocusPreview == nil)
        lyra.center.setHidden(false)
        #expect(gold.center.offer(squirtle) == nil && lyra.center.offer(charmander) == nil)
        gold.center.previewFocus(on: squirtle)
        gold.center.confirm()
        #expect(lyra.center.session?.theirFocusPreview == nil && lyra.center.session?.theyConfirmed == true)
        #expect(lyra.center.session?.theirOffer?.id == squirtle)
        #expect(gold.game == before.0 && lyra.game == before.1)
        lyra.center.previewFocus(on: charmander)
        lyra.center.cancel()
        #expect(gold.center.session?.theirFocusPreview == nil && gold.center.session?.phase == .ended(.peerCancelled))
    }

    @Test func anOlderPeerCanTradeWithoutReceivingCursorPreviews() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        // The previous version uses the same accept envelope without the capability.
        lyra.link.drops = { message in
            guard case .accept(let trainer, _, _, _) = message else { return false }
            gold.link.onMessage?(.accept(trainer))
            return true
        }
        lyra.center.accept()
        #expect(gold.center.session?.phase == .choosing && gold.center.session?.supportsFocusPreview == false)
        gold.link.drops = { message in
            if case .focus = message { Issue.record("Sent a preview to an older peer") }
            return false
        }
        let squirtle = try #require(gold.game.activeID), charmander = try #require(lyra.game.activeID)
        gold.center.previewFocus(on: squirtle)
        #expect(gold.center.offer(squirtle) == nil && lyra.center.offer(charmander) == nil)
        gold.center.confirm()
        lyra.center.confirm()
        #expect(gold.center.completed?.received.id == charmander && lyra.center.completed?.received.id == squirtle)
    }

    /// The sequence is the original's seven phases back to back, about 24 seconds at 60 frames per second.
    @Test func tradeSequencePhasesFollowTheOriginalOrderAndLengths() {
        #expect(HGSSTradeSequence.Phase.allCases.map(\.frames) == [282, 324, 131, 86, 131, 188, 290])
        #expect(HGSSTradeSequence.totalFrames == 1432)
        #expect(HGSSTradeSequence.locate(0)?.phase == .send && HGSSTradeSequence.locate(281)?.local == 281)
        #expect(HGSSTradeSequence.locate(282)?.phase == .tube && HGSSTradeSequence.locate(282)?.local == 0)
        #expect(HGSSTradeSequence.locate(1431)?.phase == .receive && HGSSTradeSequence.locate(1432) == nil && HGSSTradeSequence.locate(-1) == nil)
        // Send: the ball appears where the Pokémon turned to light, bounces on the floor line and comes to rest there.
        #expect(HGSSTradeSequence.sendBall(204) == nil)
        let thrown = HGSSTradeSequence.sendBall(205), resting = HGSSTradeSequence.sendBall(281)
        #expect(thrown?.y.rounded() == 62 && thrown?.screen == .lower)
        #expect(resting?.y.rounded() == 101 && (resting?.x ?? 0) > 128)
        // Tube: the picture zooms out from 3.56× to 1×, then scrolls 512 px; the ball leaves the lower screen and returns on the upper.
        #expect(HGSSTradeSequence.tubeScale(0) < 0.29 && HGSSTradeSequence.tubeScale(35) == 1 && HGSSTradeSequence.tubeScale(200) == 1)
        #expect(HGSSTradeSequence.tubeScroll(160) == 0 && HGSSTradeSequence.tubeScroll(281) == 512)
        #expect(HGSSTradeSequence.tubeBall(60)?.screen == .lower && HGSSTradeSequence.tubeBall(200)?.screen == .upper)
        #expect(HGSSTradeSequence.rings(1, from: 1, until: 128, outward: true).isEmpty)
        #expect(HGSSTradeSequence.rings(11, from: 1, until: 128, outward: true) == [5])
        #expect(HGSSTradeSequence.rings(59, from: 58, until: 129, outward: false) == [14])
        // Wormhole: the two Pokémon pass each other and both stop with their top edge at 48.
        #expect(HGSSTradeSequence.wormhole(8) == nil)
        let passed = HGSSTradeSequence.wormhole(85)
        #expect(passed?.sending.rounded() == 48 && passed?.receiving.rounded() == 48)
        #expect(HGSSTradeSequence.message(.send, 100) == .byeBye && HGSSTradeSequence.message(.receive, 150) == .sentOver)
        #expect(HGSSTradeSequence.fade(.flyby, 131).white && HGSSTradeSequence.fade(.flyby, 131).amount == 1)
        #expect(HGSSTradeSequence.timeOfDay(hour: 12) == "day" && HGSSTradeSequence.timeOfDay(hour: 18) == "evening" && HGSSTradeSequence.timeOfDay(hour: 2) == "night")
    }

    @Test func decliningOrCancellingChangesNothing() throws {
        let (gold, lyra) = pair()
        let lyraCard = try #require(lyra.game.tradeTrainer)
        let before = (gold.game, lyra.game)
        gold.center.request(lyraCard)
        lyra.center.decline()
        #expect(gold.center.session?.phase == .ended(.declined))
        gold.center.dismissEnding(); lyra.center.dismissEnding()
        #expect(gold.center.session == nil && lyra.center.session == nil)

        gold.center.request(lyraCard)
        lyra.center.accept()
        #expect(gold.center.offer(gold.game.activeID ?? UUID()) == nil)
        lyra.center.cancel()
        #expect(gold.center.session?.phase == .ended(.peerCancelled))
        #expect(gold.game == before.0 && lyra.game == before.1)
    }

    /// The other Mac is not trusted: an offer no save could hold ends the session instead of reaching the save.
    @Test func anIllegalOfferEndsTheSession() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        var forged = GamePokemon(species: "Mewtwo", level: 5)
        forged.hp = forged.maxHP + 500
        lyra.link.send(.offer(forged, revision: UUID()))
        #expect(gold.center.session?.phase == .ended(.failed(.illegalPokemon)))
        // The sender is told why (spec 2026-11-27-tampered-trade-notice), not just that the trade was cancelled.
        #expect(lyra.center.session?.phase == .ended(.failed(.offerRefused)))
        #expect(gold.game.pokemon.map(\.name) == ["Squirtle"])
    }

    /// An edited Pokémon is stopped on the owner's side with the reason, before the other trainer ever sees it.
    @Test func anEditedPokemonCannotBeOfferedAndTheOwnerIsToldWhy() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        // An edited save: the starter's HP is above what its stats allow.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(lyra.game)) as? [String: Any])
        var party = try #require(json["pokemon"] as? [[String: Any]])
        party[0]["hp"] = 999
        json["pokemon"] = party
        lyra.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(lyra.game.pokemon[0].hp == 999)
        #expect(lyra.center.offer(lyra.game.pokemon[0].id) == .tamperedPokemon)
        #expect(gold.center.session?.theirOffer == nil && gold.game.blockedTraders.isEmpty)
        #expect(lyra.center.session?.phase == .choosing)

        // Enter on the dimmed card shows the reason in the screen's own line; saved for the UI audit.
        let bundle = Bundle(for: PairedTradeLink.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let screen = HGSSTradeScreen(center: lyra.center, game: lyra.game, icon: { _, size in AnyView(Circle().fill(HGSS.ink.opacity(0.25)).frame(width: size, height: size)) }, sprite: { _ in nil }, onClose: {})
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: AnyView(screen))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
        #expect(GameKeyboardRouter.shared.route(enter, in: window))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        #expect(gold.center.session?.theirOffer == nil)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("trade-tampered-notice.png"))
    }

    /// Offering a Pokémon that breaks the rules blocks that trainer (spec 2026-11-23-offline-save-and-trade-protection):
    /// they leave the list of trainers to ask, their requests are answered without the player, and the player
    /// can lift the block.
    @Test func aTrainerWhoOffersAnIllegalPokemonIsBlockedUntilThePlayerLiftsIt() throws {
        let (gold, lyra) = pair()
        let goldCard = try #require(gold.game.tradeTrainer), lyraCard = try #require(lyra.game.tradeTrainer)
        gold.center.request(lyraCard)
        lyra.center.accept()
        var forged = GamePokemon(species: "Mewtwo", level: 5)
        forged.hp = forged.maxHP + 500
        lyra.link.send(.offer(forged, revision: UUID()))
        #expect(gold.game.blockedTraders == [lyraCard.id] && gold.game.pokemon.map(\.name) == ["Squirtle"])
        #expect(gold.center.peers.isEmpty && gold.center.blockedPeers == [lyraCard])
        gold.center.dismissEnding(); lyra.center.dismissEnding()

        // Blocked: Gold cannot ask her, and her request is declined for him without a question.
        gold.center.request(lyraCard)
        #expect(gold.center.session == nil)
        lyra.center.request(goldCard)
        #expect(gold.center.session == nil && lyra.center.session?.phase == .ended(.unavailable(.unavailable)))
        lyra.center.dismissEnding()
        // The honest side of an ordinary rejection is not blocked: owning the Pokémon already is not cheating.
        #expect(lyra.game.blockedTraders.isEmpty)

        gold.center.unblock(lyraCard)
        #expect(gold.game.blockedTraders.isEmpty && gold.center.peers == [lyraCard] && gold.center.notice != nil)
        lyra.center.request(goldCard)
        #expect(gold.center.session?.phase == .incoming)
    }

    @Test func aTradeThatCannotBeSavedIsCancelledForThatPlayer() throws {
        let (gold, lyra) = pair()
        gold.savesFail = true
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        #expect(gold.center.offer(gold.game.activeID ?? UUID()) == nil)
        #expect(lyra.center.offer(lyra.game.activeID ?? UUID()) == nil)
        lyra.center.confirm()
        gold.center.confirm()
        #expect(gold.center.completed == nil && gold.center.session?.phase == .ended(.failed(.saveFailed)))
        #expect(gold.game.pokemon.map(\.name) == ["Squirtle"])
        // Lyra had already saved her half: it is taken back, so nothing was copied or lost.
        #expect(lyra.center.completed == nil && lyra.center.session?.phase == .ended(.failed(.peerFailed)))
        #expect(lyra.game.pokemon.map(\.name) == ["Charmander"])
    }

    private func confirmedPair(timing: TradeCenter.Timing = .init(), beforeLastConfirm: (Player, Player) -> Void = { _, _ in }) throws -> (Player, Player) {
        let (gold, lyra) = pair(timing: timing)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        #expect(gold.center.offer(gold.game.activeID ?? UUID()) == nil)
        #expect(lyra.center.offer(lyra.game.activeID ?? UUID()) == nil)
        gold.center.confirm()
        beforeLastConfirm(gold, lyra)
        lyra.center.confirm()
        return (gold, lyra)
    }

    /// The trade plays only once both saved. If the other side's "saved" line is lost, the trade still stands.
    @Test func aLostSavedLineDoesNotHoldTheTrade() async throws {
        var timing = TradeCenter.Timing(); timing.commit = .milliseconds(30)
        let (gold, lyra) = try confirmedPair(timing: timing) { gold, _ in gold.link.drops = { $0 == .committed } }
        #expect(gold.center.completed != nil)
        #expect(lyra.center.completed == nil && lyra.center.isSaving && lyra.game.pokemon.map(\.name) == ["Squirtle"])
        try await Task.sleep(for: .milliseconds(200))
        #expect(lyra.center.completed != nil && lyra.game.pokemon.map(\.name) == ["Squirtle"])
    }

    @Test func aConnectionLostAfterBothConfirmedLeavesTheTradeInPlace() throws {
        let (gold, lyra) = try confirmedPair { gold, _ in gold.link.drops = { $0 == .committed } }
        #expect(lyra.center.isSaving)
        gold.link.disconnect()
        #expect(lyra.center.completed != nil && gold.game.pokemon.map(\.name) == ["Charmander"])
    }

    /// Cancelling while the other side's confirmation is on its way: the side that saved takes it back.
    @Test func aCancelThatCrossesTheLastConfirmationUndoesTheSwap() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        #expect(gold.center.offer(gold.game.activeID ?? UUID()) == nil)
        #expect(lyra.center.offer(lyra.game.activeID ?? UUID()) == nil)
        gold.center.confirm()
        // Lyra confirms, but Gold has cancelled before her line arrives.
        lyra.link.drops = { message in
            switch message {
            case .confirmOffers, .committed: true
            default: false
            }
        }
        lyra.center.confirm()
        lyra.link.drops = { _ in false }
        #expect(lyra.game.pokemon.map(\.name) == ["Squirtle"] && lyra.center.isSaving)
        gold.center.cancel()
        #expect(lyra.center.session?.phase == .ended(.failed(.peerFailed)))
        #expect(lyra.game.pokemon.map(\.name) == ["Charmander"] && gold.game.pokemon.map(\.name) == ["Squirtle"])
    }

    /// The failure the two Macs cannot see at the time: one saved, the other's "could not save" never arrived.
    /// The save remembers the trade, and meeting that trainer again takes it back.
    @Test func aTradeSavedOnOneSideOnlyIsTakenBackWhenTheTwoMeetAgain() async throws {
        var timing = TradeCenter.Timing(); timing.commit = .milliseconds(30)
        let (gold, lyra) = try confirmedPair(timing: timing) { gold, _ in gold.savesFail = true; gold.link.drops = { $0 == .cancel } }
        try await Task.sleep(for: .milliseconds(200))
        // Lyra believes the trade stands; Gold never saved it.
        #expect(lyra.center.completed != nil && lyra.game.pokemon.map(\.name) == ["Squirtle"] && gold.game.pokemon.map(\.name) == ["Squirtle"])
        #expect(lyra.game.unsettledTrade?.given.name == "Charmander" && gold.game.unsettledTrade == nil)
        lyra.center.finishTrade(); gold.center.dismissEnding()
        gold.center.close(); lyra.center.close()
        gold.savesFail = false; gold.link.drops = { _ in false }
        gold.center.open(); lyra.center.open()
        #expect(lyra.game.pokemon.map(\.name) == ["Charmander"] && lyra.game.unsettledTrade == nil && lyra.center.notice != nil)
        #expect(gold.game.pokemon.map(\.name) == ["Squirtle"] && lyra.center.session == nil && gold.center.session == nil)
    }

    /// Both saved but one never heard so: asking settles it without changing anything.
    @Test func aTradeBothSavedIsOnlyMarkedSettledWhenTheTwoMeetAgain() async throws {
        var timing = TradeCenter.Timing(); timing.commit = .milliseconds(30)
        let (gold, lyra) = try confirmedPair(timing: timing) { gold, _ in gold.link.drops = { $0 == .committed } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(lyra.game.unsettledTrade != nil && gold.game.unsettledTrade == nil)
        gold.center.finishTrade(); lyra.center.finishTrade()
        gold.center.close(); lyra.center.close()
        gold.link.drops = { _ in false }
        gold.center.open(); lyra.center.open()
        #expect(lyra.game.unsettledTrade == nil && lyra.center.notice == nil)
        #expect(lyra.game.pokemon.map(\.name) == ["Squirtle"] && gold.game.pokemon.map(\.name) == ["Charmander"])
    }

    @Test func aHiddenPanelKeepsTheTradeAndReportsWhatTheOtherTrainerDoes() throws {
        let (gold, lyra) = pair()
        lyra.center.setHidden(true)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        #expect(lyra.center.isOpen && lyra.center.session?.phase == .incoming && lyra.center.needsScreen)
        #expect(lyra.notices.count == 1)
        lyra.center.open()
        #expect(!lyra.center.isHidden)
        lyra.center.accept()
        gold.center.setHidden(true)
        #expect(lyra.center.offer(lyra.game.activeID ?? UUID()) == nil)
        #expect(gold.center.session?.theirOffer?.name == "Charmander" && gold.notices.count == 1)
        gold.center.setHidden(false)
        #expect(gold.center.offer(gold.game.activeID ?? UUID()) == nil)
        gold.center.confirm()
        gold.center.setHidden(true)
        lyra.center.confirm()
        #expect(gold.center.completed != nil && gold.notices.count == 2 && lyra.notices.count == 1)
    }

    @Test func anUnansweredRequestIsWithdrawnAndAnIdleHiddenScreenStops() async throws {
        var timing = TradeCenter.Timing(); timing.answer = .milliseconds(30); timing.hiddenIdle = .milliseconds(30)
        let (gold, lyra) = pair(timing: timing)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        try await Task.sleep(for: .milliseconds(200))
        #expect(gold.center.session?.phase == .ended(.timedOut))
        #expect(lyra.center.session?.phase == .ended(.peerCancelled))
        gold.center.dismissEnding(); lyra.center.dismissEnding()
        lyra.center.setHidden(true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!lyra.center.isOpen && gold.center.peers.isEmpty)
    }

    @Test func aHiddenDisconnectNotifiesAndStopsAdvertisingAfterTheIdleWait() async throws {
        var timing = TradeCenter.Timing(); timing.hiddenIdle = .milliseconds(30)
        let (gold, lyra) = pair(timing: timing)
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        lyra.center.setHidden(true)
        gold.link.disconnect()
        #expect(lyra.center.session?.phase == .ended(.disconnected))
        #expect(lyra.notices.count == 1)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!lyra.center.isOpen && gold.center.peers.isEmpty)
    }

    @Test func aPendingRecoveryPreventsStartingOrReceivingNewTrades() throws {
        let (gold, lyra) = pair()
        let goldCard = try #require(gold.game.tradeTrainer), lyraCard = try #require(lyra.game.tradeTrainer)
        let previousTrade = UUID()
        let rejection = gold.game.trade(giving: try #require(gold.game.activeID),
                                        receiving: GamePokemon(species: "Pidgey", level: 5), record: (previousTrade, UUID()))
        #expect(rejection == nil)

        gold.center.request(lyraCard)
        #expect(gold.center.session == nil && lyra.center.session == nil)
        lyra.center.request(goldCard)
        #expect(gold.center.session == nil && lyra.center.session?.phase == .ended(.unavailable(.busy)))
        lyra.center.dismissEnding()

        gold.game.settleTrade(previousTrade)
        gold.center.request(lyraCard)
        #expect(lyra.center.session?.phase == .incoming)
    }

    @Test func closingTheScreenEndsTheOtherSidesSession() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        gold.center.close()
        #expect(!gold.center.isOpen && gold.center.session == nil)
        #expect(lyra.center.session?.phase == .ended(.peerCancelled))
        #expect(lyra.center.peers.isEmpty)
    }

    @Test func withoutATrainerCardTheScreenStaysClosed() {
        let link = PairedTradeLink()
        var game = TrainerGame(); game.chooseLocalStarter("Squirtle", seed: 1)
        let center = TradeCenter(link: link, game: { game }, apply: { _, _ in true })
        center.open()
        #expect(!center.isOpen && link.trainer == nil)
    }
}
