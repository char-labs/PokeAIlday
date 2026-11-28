import AppKit
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Two battle links wired to each other in memory, so a whole nearby battle runs without a network.
@MainActor
final class PairedBattleLink: BattleLink {
    var onPeers: (([TradeTrainer]) -> Void)?
    var onMessage: ((BattleLinkMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    var onStatus: ((TradeLinkStatus) -> Void)?
    var peerVersions: [UUID: String] = [:]
    /// The version this side advertises.
    var version = "0.2.14 (36)"
    /// Lines this side loses on the way out, as a network would.
    var drops: (BattleLinkMessage) -> Bool = { _ in false }
    private(set) var sent: [BattleLinkMessage] = []
    weak var other: PairedBattleLink?
    private(set) var trainer: TradeTrainer?
    private var connected = false

    func start(as trainer: TradeTrainer) {
        self.trainer = trainer
        announce(); other?.announce()
    }
    func stop() { disconnect(); trainer = nil; other?.announce() }
    func connect(to peer: TradeTrainer) { connected = true; other?.connected = true }
    func send(_ message: BattleLinkMessage) {
        sent.append(message)
        guard connected, !drops(message), let other else { return }
        // Lines wait for `flush()`: they arrive in order and never inside the sender's own call, as over a socket.
        Self.queue.append((other, message))
    }
    private static var queue: [(PairedBattleLink, BattleLinkMessage)] = []

    /// Delivers every waiting line, including the replies they cause.
    static func flush() {
        while !queue.isEmpty {
            let (target, line) = queue.removeFirst()
            target.onMessage?(line)
        }
    }
    func disconnect() {
        guard connected else { return }
        connected = false
        if other?.connected == true { other?.connected = false; other?.onDisconnect?() }
    }
    func announce() {
        if let other, let trainer = other.trainer { peerVersions = [trainer.id: other.version] } else { peerVersions = [:] }
        onPeers?([other?.trainer].compactMap { $0 })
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

    @Test func anUnconfirmedBattleIsRetractedWhenThePeerDidNotRecordIt() throws {
        let gold = Player("Gold", party: [("Charizard", 90)]), lyra = Player("Lyra", party: [("Caterpie", 2)])
        let battle = UUID()
        gold.game.recordLinkBattle(id: battle, peer: lyra.card, outcome: .win, at: Date())
        let kept = UUID()
        gold.game.recordLinkBattle(id: kept, peer: lyra.card, outcome: .win, at: Date())
        lyra.game.recordLinkBattle(id: kept, peer: gold.card, outcome: .loss, at: Date())
        gold.link.other = lyra.link; lyra.link.other = gold.link
        lyra.center.open()
        PairedBattleLink.flush()
        gold.center.open()
        PairedBattleLink.flush()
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
        #expect(gold.notices.last == "Gold는 Lyra에게 이겼다!")
        // Shown again, the screen still has the result to show, and the list then carries the new score.
        gold.center.setHidden(false)
        PairedBattleLink.flush()
        #expect(outcome(gold) == .win)
        gold.center.dismissEnding()
        #expect(HGSSLinkBattleScreen.recordText(gold.game.linkBattleRecords[lyra.card.id]) == "1승 0패")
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
        // Enter on 3vs3 (the first option, dimmed) shows the original line instead of asking.
        let (window, host) = hosted(.size(lyra.card, .single))
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                  context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        #expect(GameKeyboardRouter.shared.route(enter, in: window))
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
}
