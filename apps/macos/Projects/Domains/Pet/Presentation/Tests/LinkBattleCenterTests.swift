import AppKit
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Battle links wired to each other in memory, so a whole nearby battle runs without a network.
/// Like the Bonjour link, a link holds one connection at a time: `connect` while one is held keeps the old one,
/// every line goes through JSON, and a line still on its way when its connection is dropped is lost.
/// A caller that reaches a link holding someone else gets `onBusyMessage`'s reply to its first line (if any),
/// then is hung up on.
@MainActor
final class PairedBattleLink: BattleLink {
    var onPeers: (([TradeTrainer]) -> Void)?
    var onMessage: ((BattleLinkMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    var onStatus: ((TradeLinkStatus) -> Void)?
    var onBusyMessage: ((BattleLinkMessage) -> BattleLinkMessage?)?
    var peerVersions: [UUID: String] = [:]
    /// The version this side advertises.
    var version = "0.2.14 (36)"
    /// Lines this side loses on the way out, as a network would.
    var drops: (BattleLinkMessage) -> Bool = { _ in false }
    private(set) var sent: [BattleLinkMessage] = []
    weak var other: PairedBattleLink?
    /// More trainers on the same network.
    var neighbours: [PairedBattleLink] = []
    private(set) var trainer: TradeTrainer?
    private weak var connection: PairedBattleLink?
    /// Links that connected while this one held another connection; each is answered once and hung up on.
    private var busyCallers: [PairedBattleLink] = []
    var isConnected: Bool { connection != nil }

    private var everyone: [PairedBattleLink] { ([other].compactMap { $0 } + neighbours).filter { $0.trainer != nil } }

    func start(as trainer: TradeTrainer) {
        self.trainer = trainer
        announce(); for link in everyone { link.announce() }
    }
    func stop() { disconnect(); let others = everyone; trainer = nil; for link in others { link.announce() } }
    func connect(to peer: TradeTrainer) {
        guard connection == nil, let link = everyone.first(where: { $0.trainer?.id == peer.id }) else { return }
        connection = link
        if link.connection == nil { link.connection = self } else if link.connection !== self { link.busyCallers.append(self) }
    }
    func sendFinal(_ message: BattleLinkMessage) {
        guard let target = connection else { return }
        send(message)
        connection = nil
        Self.queue.append((self, target, nil))
    }
    func send(_ message: BattleLinkMessage) {
        sent.append(message)
        guard let connection, !drops(message) else { return }
        // Lines wait for `flush()`: they arrive in order and never inside the sender's own call, as over a socket.
        Self.queue.append((self, connection, try! JSONEncoder().encode(message)))
    }
    /// A nil line hangs up: `to` hears its connection to `from` end.
    private static var queue: [(from: PairedBattleLink, to: PairedBattleLink, line: Data?)] = []

    /// Delivers every waiting line, including the replies they cause.
    static func flush() {
        while !queue.isEmpty {
            let (sender, target, line) = queue.removeFirst()
            guard let line else {
                if target.connection === sender { target.connection = nil; target.onDisconnect?() }
                continue
            }
            let message = try! JSONDecoder().decode(BattleLinkMessage.self, from: line)
            if target.connection === sender { target.onMessage?(message); continue }
            guard let index = target.busyCallers.firstIndex(where: { $0 === sender }) else { continue }
            target.busyCallers.remove(at: index)
            if let reply = target.onBusyMessage?(message) { queue.append((target, sender, try! JSONEncoder().encode(reply))) }
            queue.append((target, sender, nil))
        }
    }
    func disconnect() {
        guard let link = connection else { return }
        connection = nil
        link.busyCallers.removeAll { $0 === self }
        if link.connection === self { link.connection = nil; link.onDisconnect?() }
    }
    func announce() {
        let others = everyone
        peerVersions = Dictionary(uniqueKeysWithValues: others.compactMap { link in link.trainer.map { ($0.id, link.version) } })
        onPeers?(others.compactMap(\.trainer))
    }
}

@MainActor
struct LinkBattleCenterTests {
    @MainActor final class Player {
        var game: TrainerGame
        var savesFail = false
        let link = PairedBattleLink()
        var timing = TradeCenter.Timing()
        var notices: [String] = []
        lazy var center: LinkBattleCenter = {
            let center = LinkBattleCenter(link: link, appVersion: link.version, timing: timing,
                                          game: { [unowned self] in self.game }, apply: { [unowned self] _, change in
                guard !self.savesFail else { return false }
                change(&self.game)
                return true
            })
            center.onAttention = { [unowned self] _, text in self.notices.append(text) }
            return center
        }()
        init(_ name: String, party: [(String, Int)], seed: UInt64 = 1) {
            game = TrainerGame()
            game.setTrainer(name: name, appearance: .male)
            game.pokemon = party.enumerated().map { index, entry in
                var pet = GamePokemon(species: entry.0, level: entry.1)
                var random = LocalBattleRandom(state: seed + UInt64(index))
                pet.refreshLocalStats(random: &random)
                return pet
            }
        }
        var card: TradeTrainer { game.tradeTrainer! }
    }

    static func pair(gold goldParty: [(String, Int)] = [("Charizard", 90)],
                     lyra lyraParty: [(String, Int)] = [("Caterpie", 2), ("Weedle", 2), ("Magikarp", 2)],
                     timing: TradeCenter.Timing = .init(), lyraVersion: String = "0.2.14 (36)") -> (Player, Player) {
        let gold = Player("Gold", party: goldParty, seed: 1), lyra = Player("Lyra", party: lyraParty, seed: 9)
        gold.timing = timing; lyra.timing = timing
        lyra.link.version = lyraVersion
        gold.link.other = lyra.link; lyra.link.other = gold.link
        gold.center.open(); lyra.center.open()
        PairedBattleLink.flush()
        return (gold, lyra)
    }

    /// A move with power and PP, or the replacement a mid-turn pause asks for.
    static func autoAction(_ engine: LinkBattleEngine) -> BattleLinkAction {
        let game = engine.viewerGame
        if engine.step > 0 { return .replacement(game.pokemon.first { $0.id != game.activeID && $0.hp > 0 }!.id) }
        let moves = game.active!.moves
        return .move(slot: moves.indices.first { moves[$0].power > 0 && moves[$0].pp > 0 } ?? 0)
    }

    /// Both trainers pick automatically until neither is asked for anything.
    static func play(_ gold: Player, _ lyra: Player) {
        for _ in 0..<300 {
            var chose = false
            for (player, side) in [(gold, LinkBattleSide.requester), (lyra, .accepter)] {
                if player.center.session?.phase == .battling, let engine = player.center.engine, engine.awaiting.contains(side) {
                    player.center.choose(autoAction(engine)); PairedBattleLink.flush(); chose = true
                }
            }
            if !chose { return }
        }
    }

    private func outcome(_ player: Player) -> LinkBattleOutcome? {
        if case let .finished(outcome) = player.center.session?.phase { outcome } else { nil }
    }

    @Test func blockingAnIncomingBattleDeclinesAndHidesTheTrainerUntilUnblocked() {
        let (gold, lyra) = Self.pair()
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(lyra.center.setBlocked(gold.card.id, true))
        PairedBattleLink.flush()
        #expect(lyra.center.session == nil && lyra.center.peers.isEmpty)
        gold.center.dismissEnding()
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(lyra.center.session == nil && lyra.notices.isEmpty)
        #expect(lyra.center.setBlocked(gold.card.id, false))
        #expect(lyra.center.peers == [gold.card])
    }

    @Test func disabledBattlesAreQuietAndCanBeEnabledAgain() {
        let (gold, lyra) = Self.pair()
        lyra.center.preferences.battles = false
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(gold.center.session?.declineReason == .unavailable)
        #expect(lyra.center.session == nil && lyra.notices.isEmpty)
        gold.center.dismissEnding()
        lyra.center.preferences.battles = true
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(lyra.center.session?.phase == .incoming)
    }

    @Test func backgroundBattleWaitsForExplicitAnswer() {
        let (gold, lyra) = Self.pair()
        lyra.center.close()
        let limit = NearbyInvitationLimit()
        var now = ContinuousClock.now
        lyra.center.listenForInvitations { limit.admit($0, now: now) }
        PairedBattleLink.flush()
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(!lyra.center.isOpen && lyra.notices.count == 1)
        lyra.center.open()
        #expect(lyra.center.session?.phase == .incoming)
        lyra.center.answer(false)
        PairedBattleLink.flush()
        #expect(lyra.center.session == nil && lyra.center.engine == nil)
        #expect(!lyra.game.isBlocked(gold.card.id))
        lyra.center.close()
        gold.center.dismissEnding()
        PairedBattleLink.flush()
        now += .seconds(30)
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(lyra.center.session?.phase == .incoming && lyra.notices.count == 2)
    }

    @Test func requestAcceptAndFinishRecordsBothSides() throws {
        let (gold, lyra) = Self.pair()
        #expect(gold.center.peers == [lyra.card] && gold.center.versionMatches(lyra.card))
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(gold.center.session?.phase == .requesting && lyra.center.session?.phase == .incoming)
        lyra.center.answer(true)
        PairedBattleLink.flush()
        #expect(gold.center.session?.phase == .choosingEntries && lyra.center.session?.phase == .choosingEntries)
        gold.center.enter(gold.game.pokemon)
        PairedBattleLink.flush()
        lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        #expect(gold.center.session?.phase == .battling && lyra.center.session?.phase == .battling)
        Self.play(gold, lyra)
        #expect(!gold.center.pendingSteps.isEmpty && !lyra.center.pendingSteps.isEmpty)

        #expect(outcome(gold) == .win && outcome(lyra) == .loss)
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 1)
        #expect(lyra.game.linkBattleRecords[gold.card.id]?.losses == 1)
        // Each side heard the other's `recorded`, so neither keeps an unconfirmed result.
        #expect(gold.game.unconfirmedLinkBattles.isEmpty && lyra.game.unconfirmedLinkBattles.isEmpty)
        gold.center.dismissEnding(); lyra.center.dismissEnding()
        #expect(gold.center.session == nil && lyra.center.session == nil)
    }

    @Test func aDeclineShowsTheOriginalRefusal() throws {
        let (gold, lyra) = Self.pair()
        gold.center.request(lyra.card, rule: .flat, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(false)
        PairedBattleLink.flush()
        let session = try #require(gold.center.session)
        #expect(session.phase == .ended(.declined) && session.declineReason == .refused)
        // The trainer who said no is back on the list.
        #expect(lyra.center.session == nil)
        #expect(HGSSLinkBattleScreen.text(for: .declined, session: session) == "Lyra에게 거절당했습니다...")
        #expect(L10n.t("{name}에게 거절당했습니다...", in: .english, ["name": "Lyra"]) == "Lyra refused...")
    }

    @Test func noAnswerInSixtySecondsWithdrawsTheRequest() async throws {
        var timing = TradeCenter.Timing()
        timing.answer = .milliseconds(50)
        let (gold, lyra) = Self.pair(timing: timing)
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        try await Task.sleep(for: .milliseconds(200))
        PairedBattleLink.flush()
        #expect(gold.center.session?.phase == .ended(.timedOut))
        #expect(lyra.center.session?.phase == .ended(.peerCancelled))
    }

    @Test func aDifferentVersionIsDimmedAndCannotBeRequested() throws {
        let (gold, lyra) = Self.pair(lyraVersion: "0.2.15 (37)")
        #expect(gold.center.peers == [lyra.card] && !gold.center.versionMatches(lyra.card))
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(gold.center.session == nil && lyra.center.session == nil)
        // A request from the other version reaches nobody's screen: the app answers and both end.
        lyra.center.request(gold.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(lyra.center.session == nil)
        let request = LinkBattleSession(requesting: gold.card, as: lyra.card, rule: .single, size: .free, appVersion: "0.2.15 (37)")
        gold.link.connect(to: lyra.card)
        gold.link.onMessage?(try #require(request.requestMessage))
        PairedBattleLink.flush()
        #expect(gold.center.session == nil)
        #expect(gold.link.sent.contains { if case .accept = $0 { true } else { false } })
    }

    static var quickReconcile: TradeCenter.Timing {
        var timing = TradeCenter.Timing()
        timing.reconcileWait = .milliseconds(50); timing.reconcileAnswer = .milliseconds(150); timing.hiddenIdle = .milliseconds(100)
        return timing
    }

    /// Lets the waiting side's turn come and delivers what it sends.
    /// Lines keep arriving while the timers run, as over a socket.
    static func settleReconciliation() async throws {
        for _ in 0..<20 {
            PairedBattleLink.flush()
            try await Task.sleep(for: .milliseconds(10))
        }
        PairedBattleLink.flush()
    }

    static func questions(_ link: PairedBattleLink) -> Int {
        link.sent.filter { if case .battleOutcome(_, nil) = $0 { true } else { false } }.count
    }

    @Test func anUnconfirmedBattleIsRetractedWhenThePeerDidNotRecordIt() async throws {
        let gold = Player("Gold", party: [("Charizard", 90)]), lyra = Player("Lyra", party: [("Caterpie", 2)])
        gold.timing = Self.quickReconcile; lyra.timing = Self.quickReconcile
        let battle = UUID()
        gold.game.recordLinkBattle(id: battle, peer: lyra.card, outcome: .win, at: Date())
        let kept = UUID()
        gold.game.recordLinkBattle(id: kept, peer: lyra.card, outcome: .win, at: Date())
        lyra.game.recordLinkBattle(id: kept, peer: gold.card, outcome: .loss, at: Date())
        gold.link.other = lyra.link; lyra.link.other = gold.link
        lyra.center.open()
        PairedBattleLink.flush()
        gold.center.open()
        try await Self.settleReconciliation()
        // Both were asked about on sight, without a request: one is confirmed, the other taken back.
        #expect(gold.game.unconfirmedLinkBattles.isEmpty)
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 1)
        #expect(gold.center.notice == "지난 대전이 상대에게 기록되지 않아 전적에서 뺐어요.")
        #expect(gold.center.session == nil && lyra.center.session == nil)
    }

    @Test func resultIsSavedWhileThePanelIsClosed() throws {
        let (gold, lyra) = Self.pair()
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(true)
        PairedBattleLink.flush()
        gold.center.enter(gold.game.pokemon)
        PairedBattleLink.flush()
        lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        gold.center.setHidden(true)
        PairedBattleLink.flush()
        Self.play(gold, lyra)
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 1)
        #expect(gold.game.unconfirmedLinkBattles.isEmpty)
        #expect(gold.notices.last == "Gold은(는) Lyra에게 이겼다!")
        // Shown again, the screen still has the result to show, and the list then carries the new score.
        gold.center.setHidden(false)
        PairedBattleLink.flush()
        #expect(outcome(gold) == .win)
        gold.center.dismissEnding()
        #expect(HGSSLinkBattleScreen.recordText(gold.game.linkBattleRecords[lyra.card.id]) == "1승 0패")
    }

    /// Spec "흐름": with the panel hidden, the player hears when the battle needs their choice: at the start,
    /// once the other trainer has chosen, and after a turn resolves. A shown panel is not told.
    @Test func aHiddenPanelHearsWhenItIsItsTurn() throws {
        let (gold, lyra) = Self.pair(lyra: [("Caterpie", 50), ("Weedle", 50)])
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(true)
        PairedBattleLink.flush()
        gold.center.setHidden(true)
        gold.center.enter(gold.game.pokemon); lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        let turn = "Lyra와(과)의 대전에서 행동을 고를 차례예요."
        #expect(gold.notices == [turn])
        lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        #expect(gold.notices == [turn, turn])
        #expect(lyra.notices.isEmpty)
        #expect(L10n.t("{name|과/와}의 대전에서 행동을 고를 차례예요.", in: .english, ["name": "Lyra"]) == "It's your turn in the battle with Lyra.")
    }

    @Test func aShortPartyDimsThreeAndSix() throws {
        let (gold, lyra) = Self.pair(gold: [("Charizard", 90), ("Pikachu", 30)])
        let bundle = Bundle(for: PairedBattleLink.self)
        func hosted(_ picking: HGSSLinkBattleScreen.Picking?, pages: [String] = []) -> (NSWindow, NSHostingView<some View>) {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: HGSSLinkBattleScreen(center: gold.center, game: gold.game, onClose: {}, picking: picking, pages: pages)
                .environment(\.hgssAssetBundle, bundle))
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            return (window, host)
        }
        // The bottom of the screen: the dialogue box and the list window.
        func box(_ host: NSView) throws -> Data? {
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / host.bounds.width
            return rep.cgImage?.cropping(to: CGRect(x: 0, y: 280 * scale, width: 512 * scale, height: 104 * scale))
                .flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
        }
        // The window opens on Free (the first size two Pokémon can enter); Up twice reaches the dimmed 3vs3,
        // and Enter there shows the original line instead of asking.
        let (window, host) = hosted(.size(lyra.card, .single))
        func key(_ code: UInt16, _ character: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                          context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
        }
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        #expect(GameKeyboardRouter.shared.route(try key(126, up), in: window))
        #expect(GameKeyboardRouter.shared.route(try key(126, up), in: window))
        #expect(GameKeyboardRouter.shared.route(try key(36, "\r"), in: window))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let (expectedWindow, expected) = hosted(nil, pages: [LinkBattleCenter.partyNeeded(.three)])
        let (unchangedWindow, unchanged) = hosted(.size(lyra.card, .single))
        #expect(try box(host) == box(expected))
        #expect(try box(unchanged) != box(expected))
        #expect(gold.center.session == nil && lyra.center.session == nil)
        gold.center.request(lyra.card, rule: .single, size: .six)
        PairedBattleLink.flush()
        #expect(gold.center.session == nil)
        window.close(); expectedWindow.close(); unchangedWindow.close()
    }

    @Test func thirdTrainerCanAskBeforeFirstSenderDismissesTheRefusal() {
        let (gold, lyra) = Self.pair()
        let kris = Player("Kris", party: [("Pikachu", 30)], seed: 5)
        lyra.link.neighbours = [kris.link]; kris.link.neighbours = [lyra.link]
        kris.center.open()
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(false)
        PairedBattleLink.flush()
        #expect(!lyra.link.isConnected)
        kris.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(lyra.center.session?.peer.id == kris.card.id)
    }

    @Test func aDeclinedRequestDoesNotHoldTheNextOne() throws {
        let (gold, lyra) = Self.pair()
        let kris = Player("Kris", party: [("Pikachu", 30)], seed: 5)
        lyra.link.neighbours = [kris.link]; kris.link.neighbours = [lyra.link]
        kris.center.open()
        PairedBattleLink.flush()
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(false)
        PairedBattleLink.flush()
        #expect(!lyra.link.isConnected)
        lyra.center.request(kris.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        #expect(kris.center.session?.phase == .incoming && kris.center.session?.peer.name == "Lyra")
        #expect(lyra.center.session?.phase == .requesting)
    }

    /// Lyra is choosing entries with Kris when Gold asks her: Gold hears that she cannot battle now (not a lost
    /// connection), and her battle with Kris goes on untouched.
    @Test func aBusyTrainerSaysSoAndKeepsHerBattle() throws {
        let (gold, lyra) = Self.pair()
        let kris = Player("Kris", party: [("Pikachu", 30)], seed: 5)
        lyra.link.neighbours = [kris.link]; kris.link.neighbours = [lyra.link]
        kris.center.open()
        PairedBattleLink.flush()
        kris.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(true)
        PairedBattleLink.flush()
        try #require(lyra.center.session?.phase == .choosingEntries && kris.center.session?.phase == .choosingEntries)
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        let asked = try #require(gold.center.session)
        #expect(asked.phase == .ended(.declined) && asked.declineReason == .busy)
        #expect(HGSSLinkBattleScreen.text(for: .declined, session: asked) == "Lyra은(는) 지금 대전할 수 없어요.")
        #expect(lyra.center.session?.phase == .choosingEntries && lyra.center.session?.peer.id == kris.card.id)
        #expect(kris.center.session?.phase == .choosingEntries && lyra.link.isConnected && kris.link.isConnected)
        // The battle Gold could not join still starts.
        lyra.center.enter(lyra.game.pokemon); kris.center.enter(kris.game.pokemon)
        PairedBattleLink.flush()
        #expect(lyra.center.session?.phase == .battling && kris.center.session?.phase == .battling)
    }

    /// After declining, a question must still reach the trainer it concerns.
    @Test func aQuestionGoesToTheTrainerItIsAbout() async throws {
        let (gold, lyra) = Self.pair(timing: Self.quickReconcile)
        let kris = Player("Kris", party: [("Pikachu", 30)], seed: 5)
        kris.timing = Self.quickReconcile
        let battle = UUID()
        gold.game.recordLinkBattle(id: battle, peer: kris.card, outcome: .win, at: Date())
        kris.game.recordLinkBattle(id: battle, peer: gold.card, outcome: .loss, at: Date())
        kris.game.confirmLinkBattle(battle)
        lyra.center.request(gold.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        gold.center.answer(false)
        PairedBattleLink.flush()
        #expect(lyra.center.session?.phase == .ended(.declined) && !gold.link.isConnected)
        // Kris comes into view while Lyra has not dismissed her refusal yet.
        gold.link.neighbours = [kris.link]; kris.link.neighbours = [gold.link]
        kris.center.open()
        try await Self.settleReconciliation()
        try await Self.settleReconciliation()
        #expect(Self.questions(gold.link) == 1)
        #expect(gold.game.unconfirmedLinkBattles.isEmpty)
        #expect(gold.game.linkBattleRecords[kris.card.id]?.wins == 1)
        #expect(gold.center.notice == nil)
    }

    @Test func bothSidesHoldingTheSameBattleConfirmItWithOneQuestion() async throws {
        let gold = Player("Gold", party: [("Charizard", 90)]), lyra = Player("Lyra", party: [("Caterpie", 2)])
        gold.timing = Self.quickReconcile; lyra.timing = Self.quickReconcile
        let battle = UUID()
        gold.game.recordLinkBattle(id: battle, peer: lyra.card, outcome: .win, at: Date())
        lyra.game.recordLinkBattle(id: battle, peer: gold.card, outcome: .loss, at: Date())
        gold.link.other = lyra.link; lyra.link.other = gold.link
        gold.center.open(); lyra.center.open()
        try await Self.settleReconciliation()
        #expect(gold.game.unconfirmedLinkBattles.isEmpty && lyra.game.unconfirmedLinkBattles.isEmpty)
        #expect(Self.questions(gold.link) + Self.questions(lyra.link) == 1)
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 1 && lyra.game.linkBattleRecords[gold.card.id]?.losses == 1)
    }

    @Test func aBattleWhoseAnswerCannotBeSavedIsAskedOnce() async throws {
        let gold = Player("Gold", party: [("Charizard", 90)]), lyra = Player("Lyra", party: [("Caterpie", 2)])
        gold.timing = Self.quickReconcile; lyra.timing = Self.quickReconcile
        gold.game.recordLinkBattle(id: UUID(), peer: lyra.card, outcome: .win, at: Date())
        gold.savesFail = true
        gold.link.other = lyra.link; lyra.link.other = gold.link
        lyra.center.open(); gold.center.open()
        try await Self.settleReconciliation()
        try await Self.settleReconciliation()
        #expect(Self.questions(gold.link) == 1)
        #expect(gold.game.unconfirmedLinkBattles.count == 1)
    }

    @Test func anUnansweredQuestionHangsUp() async throws {
        let gold = Player("Gold", party: [("Charizard", 90)]), lyra = Player("Lyra", party: [("Caterpie", 2)])
        gold.timing = Self.quickReconcile; lyra.timing = Self.quickReconcile
        gold.game.recordLinkBattle(id: UUID(), peer: lyra.card, outcome: .win, at: Date())
        lyra.link.drops = { if case .battleOutcome = $0 { true } else { false } }
        gold.link.other = lyra.link; lyra.link.other = gold.link
        lyra.center.open(); gold.center.open()
        // The larger trainer ID first lets the other side ask; wait for the question either way.
        for _ in 0..<20 where Self.questions(gold.link) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(Self.questions(gold.link) == 1)
        // Hiding and showing the panel while waiting for the answer must not drop the timeout.
        gold.center.setHidden(true); gold.center.setHidden(false)
        try await Self.settleReconciliation()
        try await Self.settleReconciliation()
        #expect(Self.questions(gold.link) == 1)
        #expect(!gold.link.isConnected && !lyra.link.isConnected)
        #expect(gold.game.unconfirmedLinkBattles.count == 1)
    }

    @Test func aHiddenFinishedBattleStopsAdvertisingInTime() async throws {
        let (gold, lyra) = Self.pair(timing: Self.quickReconcile)
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(true)
        PairedBattleLink.flush()
        gold.center.enter(gold.game.pokemon); lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        gold.center.setHidden(true)
        Self.play(gold, lyra)
        #expect(outcome(gold) == .win && gold.center.isOpen)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!gold.center.isOpen)
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 1)
    }
}
