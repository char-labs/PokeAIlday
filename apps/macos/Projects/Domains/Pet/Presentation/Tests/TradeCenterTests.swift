import Foundation
import PetDomain
import Testing
@testable import PetPresentation

/// Two links wired to each other in memory, so a whole trade runs without a network.
@MainActor
final class PairedTradeLink: TradeLink {
    var onPeers: (([TradeTrainer]) -> Void)?
    var onMessage: ((TradeMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    weak var other: PairedTradeLink?
    private(set) var trainer: TradeTrainer?
    private var connected = false

    func start(as trainer: TradeTrainer) {
        self.trainer = trainer
        announce(); other?.announce()
    }
    func stop() { disconnect(); trainer = nil; other?.announce() }
    func connect(to peer: TradeTrainer) { connected = true; other?.connected = true }
    func send(_ message: TradeMessage) { if connected { other?.onMessage?(message) } }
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
        lazy var center = TradeCenter(link: link, game: { [unowned self] in self.game }, commit: { [unowned self] id, received in
            guard !self.savesFail else { return .busy }
            return self.game.trade(giving: id, receiving: received)
        })
        init(_ name: String, starter: String, seed: UInt64) {
            game = TrainerGame()
            game.setTrainer(name: name, appearance: .male)
            game.chooseLocalStarter(starter, seed: seed)
        }
    }

    private func pair() -> (Player, Player) {
        let gold = Player("Gold", starter: "Squirtle", seed: 1), lyra = Player("Lyra", starter: "Charmander", seed: 2)
        gold.link.other = lyra.link; lyra.link.other = gold.link
        gold.center.open(); lyra.center.open()
        return (gold, lyra)
    }

    @Test func twoTrainersFindEachOtherAndSwapTheirPokemon() throws {
        let (gold, lyra) = pair()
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

        #expect(gold.game.pokemon == [charmander] && lyra.game.pokemon == [squirtle])
        #expect(gold.center.completed?.received == charmander && gold.center.completed?.given == squirtle)
        #expect(lyra.center.completed?.peer.name == "Gold")
        gold.center.finishTrade(); lyra.center.finishTrade()
        #expect(gold.center.session == nil && lyra.center.completed == nil)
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
        #expect(gold.center.offer(try #require(gold.game.activeID)) == nil)
        lyra.center.cancel()
        #expect(gold.center.session?.phase == .ended(.cancelled))
        #expect(gold.game == before.0 && lyra.game == before.1)
    }

    /// The other Mac is not trusted: an offer no save could hold ends the session instead of reaching the save.
    @Test func anIllegalOfferEndsTheSession() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        var forged = GamePokemon(species: "Mewtwo", level: 5)
        forged.hp = forged.maxHP + 500
        lyra.link.send(.offer(forged))
        #expect(gold.center.session?.phase == .ended(.failed(.illegalPokemon)))
        #expect(lyra.center.session?.phase == .ended(.cancelled))
        #expect(gold.game.pokemon.map(\.name) == ["Squirtle"])
    }

    @Test func aTradeThatCannotBeSavedIsCancelledForThatPlayer() throws {
        let (gold, lyra) = pair()
        gold.savesFail = true
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        #expect(gold.center.offer(try #require(gold.game.activeID)) == nil)
        #expect(lyra.center.offer(try #require(lyra.game.activeID)) == nil)
        lyra.center.confirm()
        gold.center.confirm()
        #expect(gold.center.completed == nil && gold.center.session?.phase == .ended(.failed(.busy)))
        #expect(gold.game.pokemon.map(\.name) == ["Squirtle"])
    }

    @Test func closingTheScreenEndsTheOtherSidesSession() throws {
        let (gold, lyra) = pair()
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        gold.center.close()
        #expect(!gold.center.isOpen && gold.center.session == nil)
        #expect(lyra.center.session?.phase == .ended(.cancelled))
        #expect(lyra.center.peers.isEmpty)
    }

    @Test func withoutATrainerCardTheScreenStaysClosed() {
        let link = PairedTradeLink()
        var game = TrainerGame(); game.chooseLocalStarter("Squirtle", seed: 1)
        let center = TradeCenter(link: link, game: { game }, commit: { _, _ in nil })
        center.open()
        #expect(!center.isOpen && link.trainer == nil)
    }
}
