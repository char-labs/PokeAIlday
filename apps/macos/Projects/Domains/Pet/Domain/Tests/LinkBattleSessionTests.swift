import Foundation
import Testing
@testable import PetDomain

struct LinkBattleSessionTests {
    private static func trainer(_ name: String) -> TradeTrainer {
        var game = TrainerGame()
        game.setTrainer(name: name, appearance: .male)
        return game.tradeTrainer!
    }

    private let gold = Self.trainer("Gold"), lyra = Self.trainer("Lyra")

    private static func pokemon(_ species: String, level: Int, seed: UInt64 = 7) -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: seed)
        pet.refreshLocalStats(random: &random)
        return pet
    }

    private func pokemon(_ species: String, level: Int, seed: UInt64 = 7) -> GamePokemon { Self.pokemon(species, level: level, seed: seed) }

    // Stored, so each test sees the same Pokémon IDs every time it reads a party.
    private let strong = [Self.pokemon("Charizard", level: 90, seed: 1)]
    private let weak = [Self.pokemon("Caterpie", level: 2, seed: 2)]
    private let weakThree = ["Caterpie", "Weedle", "Magikarp"].map { Self.pokemon($0, level: 2, seed: 3) }
    private let three = ["Bulbasaur", "Pikachu", "Geodude"].map { Self.pokemon($0, level: 30, seed: 4) }

    /// Two sessions wired in memory. Lines wait in each side's inbox until delivered, so crossings can be staged.
    private struct Pair {
        var requester: LinkBattleSession
        var accepter: LinkBattleSession
        var toRequester: [BattleLinkMessage] = []
        var toAccepter: [BattleLinkMessage] = []

        mutating func send(fromRequester lines: [BattleLinkMessage]) { toAccepter += lines }
        mutating func send(fromAccepter lines: [BattleLinkMessage]) { toRequester += lines }

        /// Delivers every waiting line, including the replies they cause. Each line goes through JSON, as on the wire.
        mutating func flush() {
            while !toRequester.isEmpty || !toAccepter.isEmpty {
                if !toRequester.isEmpty { toAccepter += requester.receive(Self.wire(toRequester.removeFirst())) }
                if !toAccepter.isEmpty { toRequester += accepter.receive(Self.wire(toAccepter.removeFirst())) }
            }
        }

        static func wire(_ line: BattleLinkMessage) -> BattleLinkMessage {
            try! JSONDecoder().decode(BattleLinkMessage.self, from: JSONEncoder().encode(line))
        }

        /// A move with power and PP, or the replacement a mid-turn pause asks for.
        static func autoAction(_ session: LinkBattleSession) -> BattleLinkAction {
            let engine = session.engine!
            let game = engine.viewerGame
            if engine.step > 0 {
                return .replacement(game.pokemon.first { $0.id != game.activeID && $0.hp > 0 }!.id)
            }
            let moves = game.active!.moves
            return .move(slot: moves.indices.first { moves[$0].power > 0 && moves[$0].pp > 0 } ?? 0)
        }

        /// Both trainers pick automatically until the battle is no longer running on either side.
        mutating func play() {
            for _ in 0..<300 {
                var chose = false
                if requester.phase == .battling, requester.engine?.awaiting.contains(.requester) == true {
                    send(fromRequester: requester.choose(Self.autoAction(requester))); chose = true
                }
                if accepter.phase == .battling, accepter.engine?.awaiting.contains(.accepter) == true {
                    send(fromAccepter: accepter.choose(Self.autoAction(accepter))); chose = true
                }
                flush()
                if !chose { return }
            }
        }
    }

    private func accepted(rule: LinkBattleRule = .single, size: LinkBattleSize = .free,
                          accepterVersion: String = "0.2.14 (36)") throws -> Pair {
        let requester = LinkBattleSession(requesting: lyra, as: gold, rule: rule, size: size,
                                          appVersion: "0.2.14 (36)", seedHalf: 0xA5A5)
        let request = try #require(requester.requestMessage)
        var accepter = try #require(LinkBattleSession(incoming: request, appVersion: accepterVersion))
        let reply = accepter.accept(as: lyra, seedHalf: 0x5A5A)
        var pair = Pair(requester: requester, accepter: accepter)
        pair.send(fromAccepter: reply)
        pair.flush()
        return pair
    }

    private func battling(_ mine: [GamePokemon], _ theirs: [GamePokemon], size: LinkBattleSize = .free) throws -> Pair {
        var pair = try accepted(size: size)
        pair.send(fromRequester: pair.requester.enter(mine))
        pair.send(fromAccepter: pair.accepter.enter(theirs))
        pair.flush()
        #expect(pair.requester.phase == .battling && pair.accepter.phase == .battling)
        return pair
    }

    private func outcome(_ session: LinkBattleSession) -> LinkBattleOutcome? {
        if case let .finished(outcome) = session.phase { outcome } else { nil }
    }

    // MARK: Flow

    @Test func aFullBattleRecordsOppositeOutcomes() throws {
        var pair = try battling(strong, weakThree)
        pair.play()
        #expect(outcome(pair.requester) == .win && outcome(pair.accepter) == .loss)
        let mine = try #require(pair.requester.resultToSave), theirs = try #require(pair.accepter.resultToSave)
        #expect(mine.id == theirs.id && mine.id == pair.requester.id)
        #expect(mine.peer.name == "Lyra" && theirs.peer.name == "Gold")
        #expect(mine.outcome == .win && theirs.outcome == .loss)
        // The winner is paid by the app rule (3…9), the loser nothing.
        #expect((3...9).contains(mine.battlePoints) && theirs.battlePoints == 0)
        pair.send(fromRequester: pair.requester.saved(true))
        pair.send(fromAccepter: pair.accepter.saved(true))
        #expect(pair.requester.resultToSave == nil)
        pair.flush()
        #expect(pair.requester.peerRecorded == mine.id && pair.accepter.peerRecorded == mine.id)
    }

    @Test func partiesAreSentOnlyAfterBothAreReady() throws {
        var pair = try accepted(size: .three)
        #expect(pair.requester.phase == .choosingEntries && pair.accepter.phase == .choosingEntries)
        let first = pair.requester.enter(three)
        #expect(first == [.ready] && pair.requester.isReady)
        pair.send(fromRequester: first)
        pair.flush()
        #expect(pair.toRequester.isEmpty)
        let second = pair.accepter.enter(weakThree)
        #expect(second == [.ready, .party(weakThree)])
        pair.send(fromAccepter: second)
        pair.flush()
        #expect(pair.requester.phase == .battling && pair.accepter.phase == .battling)
        #expect(pair.requester.engine?.game.pokemon.map(\.id) == three.map(\.id))
        #expect(pair.accepter.engine?.game.pokemon.map(\.id) == three.map(\.id))
        #expect(pair.requester.engine?.digest == pair.accepter.engine?.digest)
    }

    @Test func aFreeBattleAllowsDifferentCounts() throws {
        let two = [pokemon("Charizard", level: 90, seed: 1), pokemon("Blastoise", level: 90, seed: 5)]
        let five = ["Caterpie", "Weedle", "Magikarp", "Pidgey", "Rattata"].map { pokemon($0, level: 2, seed: 6) }
        var pair = try battling(two, five)
        pair.play()
        #expect(outcome(pair.requester) == .win && outcome(pair.accepter) == .loss)
    }

    @Test func anAccepterWithTooFewPokemonDeclinesWithTheReason() throws {
        var requester = LinkBattleSession(requesting: lyra, as: gold, rule: .flat, size: .six,
                                          appVersion: "1", seedHalf: 1)
        let request = try #require(requester.requestMessage)
        var accepter = try #require(LinkBattleSession(incoming: request, appVersion: "1"))
        #expect(accepter.phase == .incoming && accepter.rule == .flat && accepter.size == .six && accepter.peer.name == "Gold")
        let reply = accepter.decline(.notEnoughPokemon)
        #expect(reply == [.decline(.notEnoughPokemon)] && accepter.phase == .ended(.declined))
        #expect(requester.receive(reply[0]).isEmpty)
        #expect(requester.phase == .ended(.declined) && requester.declineReason == .notEnoughPokemon)
    }

    @Test func aPartyBreakingTheSizeRuleIsRefused() throws {
        var pair = try accepted(size: .three)
        #expect(pair.requester.enter(Array(three.prefix(2))).isEmpty && !pair.requester.isReady)
        #expect(pair.requester.enter(three) == [.ready])
        #expect(pair.requester.receive(.ready) == [.party(three)])
        #expect(pair.requester.receive(.party(Array(weakThree.prefix(2)))) == [.cancel])
        #expect(pair.requester.phase == .ended(.refusedParty) && pair.requester.engine == nil)
    }

    @Test func leavingWhileChoosingEntriesRecordsNothing() throws {
        var pair = try accepted()
        pair.send(fromRequester: pair.requester.enter(strong))
        pair.send(fromAccepter: pair.accepter.cancel())
        pair.flush()
        #expect(pair.accepter.phase == .ended(.cancelled) && pair.requester.phase == .ended(.peerCancelled))
        #expect(pair.requester.resultToSave == nil && pair.accepter.resultToSave == nil)
    }

    @Test func aDifferentAppVersionEndsBeforeTheBattle() throws {
        let pair = try accepted(accepterVersion: "0.2.13 (35)")
        #expect(pair.accepter.phase == .ended(.versionMismatch) && pair.requester.phase == .ended(.versionMismatch))
        let request = try #require(pair.requester.requestMessage)
        var accepter = try #require(LinkBattleSession(incoming: request, appVersion: "other"))
        #expect(!accepter.peerVersionMatches)
        #expect(accepter.enter(strong).isEmpty && accepter.engine == nil)
    }

    @Test func anIllegalPartyEndsWithRefusedParty() throws {
        var pair = try accepted()
        var forged = pokemon("Pidgey", level: 10)
        forged.moves[0].pp = forged.moves[0].maxPP + 5
        #expect(pair.requester.enter(strong) == [.ready])
        #expect(pair.requester.receive(.ready) == [.party(strong)])
        #expect(pair.requester.receive(.party([forged])) == [.cancel])
        #expect(pair.requester.phase == .ended(.refusedParty))
    }

    /// The other side refused this side's party after this side had already started: its `cancel` arrives in
    /// `.battling`, and nothing says the two results differed.
    @Test func aCancelAfterThePeerRefusedMyPartyIsNotADesync() throws {
        var pair = try accepted()
        var forged = pokemon("Pidgey", level: 10)
        forged.moves[0].pp = forged.moves[0].maxPP + 5
        #expect(pair.requester.enter(strong) == [.ready])
        #expect(pair.accepter.enter(strong) == [.ready])
        #expect(pair.requester.receive(.ready) == [.party(strong)])
        _ = pair.accepter.receive(.ready)
        #expect(pair.requester.receive(.party(strong)).isEmpty && pair.requester.phase == .battling)
        let refusal = pair.accepter.receive(.party([forged]))
        #expect(refusal == [.cancel] && pair.accepter.phase == .ended(.refusedParty))
        _ = pair.requester.receive(refusal[0])
        #expect(pair.requester.phase == .ended(.peerVoided) && pair.requester.resultToSave == nil)
    }

    // MARK: Turns and digests

    @Test func aDigestMismatchVoidsTheBattle() throws {
        // An early turn.
        var early = try battling(three, three)
        early.send(fromRequester: early.requester.choose(Pair.autoAction(early.requester)))
        early.flush()
        early.send(fromAccepter: early.accepter.choose(Pair.autoAction(early.accepter)))
        #expect(early.toRequester.contains { if case .digest(turn: 1, _) = $0 { true } else { false } })
        early.toRequester = early.toRequester.map { if case .digest(let turn, _) = $0 { .digest(turn: turn, "bad") } else { $0 } }
        early.flush()
        #expect(early.requester.phase == .ended(.desynced))

        // The last turn: nothing is saved.
        var last = try battling(strong, weak)
        last.send(fromRequester: last.requester.choose(Pair.autoAction(last.requester)))
        last.flush()
        last.send(fromAccepter: last.accepter.choose(Pair.autoAction(last.accepter)))
        last.toRequester = last.toRequester.map { if case .digest(let turn, _) = $0 { .digest(turn: turn, "bad") } else { $0 } }
        last.flush()
        #expect(last.requester.phase == .ended(.desynced) && last.requester.resultToSave == nil)
        #expect(outcome(last.accepter) == .loss)
    }

    @Test func eachTurnSendsOneDigestAfterItsMidTurnChoices() throws {
        var pair = try battling(strong, weakThree)
        pair.send(fromRequester: pair.requester.choose(Pair.autoAction(pair.requester)))
        pair.flush()
        let accepterLines = pair.accepter.choose(Pair.autoAction(pair.accepter))
        // The accepter's lead fainted: the turn waits for its replacement, so no digest yet.
        #expect(accepterLines.count == 1 && pair.accepter.engine?.step == 1)
        #expect(!pair.accepter.lastSteps.isEmpty)
        pair.send(fromAccepter: accepterLines)
        pair.flush()
        let replacement = pair.accepter.choose(Pair.autoAction(pair.accepter))
        #expect(replacement.count == 2)
        guard case .digest(turn: 1, _) = replacement[1] else { Issue.record("no digest"); return }
        #expect(pair.accepter.choose(.move(slot: 9)).isEmpty)
        #expect(pair.accepter.choose(.move(slot: 0)) == [.action(turn: 2, step: 0, .move(slot: 0))])
    }

    @Test func disconnectingMidBattleSavesNothing() throws {
        // Choosing an action.
        var choosing = try battling(three, three)
        choosing.requester.disconnected()
        #expect(choosing.requester.phase == .ended(.disconnected) && choosing.requester.resultToSave == nil)

        // Waiting for the other trainer.
        var waiting = try battling(three, three)
        waiting.send(fromRequester: waiting.requester.choose(.move(slot: 0)))
        #expect(waiting.requester.engine?.awaiting == [.accepter])
        waiting.requester.disconnected()
        #expect(waiting.requester.phase == .ended(.disconnected) && waiting.requester.forfeit().isEmpty)

        // Waiting for the other trainer's mid-turn replacement.
        var midTurn = try battling(strong, weakThree)
        midTurn.send(fromRequester: midTurn.requester.choose(Pair.autoAction(midTurn.requester)))
        midTurn.send(fromAccepter: midTurn.accepter.choose(Pair.autoAction(midTurn.accepter)))
        midTurn.flush()
        #expect(midTurn.requester.engine?.awaiting == [.accepter] && midTurn.requester.engine?.step == 1)
        midTurn.requester.disconnected()
        #expect(midTurn.requester.phase == .ended(.disconnected) && midTurn.requester.resultToSave == nil)
    }

    @Test func disconnectingBeforeTheLastDigestSavesNothing() throws {
        var pair = try battling(strong, weak)
        pair.send(fromRequester: pair.requester.choose(Pair.autoAction(pair.requester)))
        pair.flush()
        pair.send(fromAccepter: pair.accepter.choose(Pair.autoAction(pair.accepter)))
        // Only the action arrives; the accepter's digest is lost with the connection.
        _ = pair.requester.receive(pair.toRequester.removeFirst())
        #expect(pair.requester.phase == .finished(nil) && pair.requester.resultToSave == nil)
        pair.requester.disconnected()
        #expect(pair.requester.phase == .ended(.disconnected) && pair.requester.resultToSave == nil)
    }

    // MARK: Forfeit

    @Test func forfeitIsALossForTheForfeiterAndAWinForThePeer() throws {
        var pair = try battling(three, three)
        let lines = pair.requester.forfeit()
        #expect(lines == [.forfeit] && outcome(pair.requester) == .loss)
        #expect(pair.requester.resultToSave?.outcome == .loss)
        pair.send(fromRequester: lines)
        pair.flush()
        #expect(outcome(pair.accepter) == .win && pair.accepter.resultToSave?.outcome == .win)
        #expect(pair.toRequester.isEmpty)
        // The connection ending after a result keeps it.
        pair.accepter.disconnected()
        #expect(outcome(pair.accepter) == .win)
    }

    @Test func forfeitCrossingTheLastActionStillCountsAsForfeit() throws {
        // The requester would win this turn, but forfeits while the accepter's last action is on its way.
        var pair = try battling(strong, weak)
        pair.send(fromRequester: pair.requester.choose(Pair.autoAction(pair.requester)))
        pair.flush()
        pair.send(fromAccepter: pair.accepter.choose(Pair.autoAction(pair.accepter)))
        #expect(pair.accepter.phase == .finished(nil))
        pair.send(fromRequester: pair.requester.forfeit())
        pair.flush()
        #expect(outcome(pair.requester) == .loss && outcome(pair.accepter) == .win)
        #expect(pair.requester.resultToSave?.outcome == .loss && pair.accepter.resultToSave?.outcome == .win)
    }

    @Test func aFailedSaveSendsNoRecorded() throws {
        var pair = try battling(strong, weak)
        pair.play()
        #expect(pair.requester.saved(false).isEmpty && pair.requester.resultToSave == nil)
        pair.send(fromAccepter: pair.accepter.saved(true))
        pair.flush()
        #expect(pair.requester.peerRecorded == pair.requester.id && pair.accepter.peerRecorded == nil)
    }

    // MARK: Reconciliation

    @Test func outcomeQueryAnswersFromRecentIDs() throws {
        let peer = lyra, battle = UUID()
        var game = TrainerGame()
        #expect(LinkBattleSession.answer(.battleOutcome(battle, recorded: nil), in: game) == .battleOutcome(battle, recorded: false))
        game.recordLinkBattle(id: battle, peer: peer, outcome: .win, at: Date())
        #expect(LinkBattleSession.answer(.battleOutcome(battle, recorded: nil), in: game) == .battleOutcome(battle, recorded: true))
        for _ in 0..<TrainerGame.linkBattleHistoryLimit { game.recordLinkBattle(id: UUID(), peer: peer, outcome: .loss, at: Date()) }
        #expect(LinkBattleSession.answer(.battleOutcome(battle, recorded: nil), in: game) == .battleOutcome(battle, recorded: true))
        #expect(LinkBattleSession.answer(.battleOutcome(battle, recorded: true), in: game) == nil)
        #expect(LinkBattleSession.answer(.ready, in: game) == nil)
        let wire = try JSONDecoder().decode(BattleLinkMessage.self, from: JSONEncoder().encode(BattleLinkMessage.battleOutcome(battle, recorded: nil)))
        #expect(wire == .battleOutcome(battle, recorded: nil))
    }
}
