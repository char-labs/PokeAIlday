import Foundation
import Testing
@testable import PetDomain

struct LinkBattleEngineTests {
    private func party(_ species: [String], level: Int = 30, seed: UInt64) throws -> [GamePokemon] {
        var random = LocalBattleRandom(state: seed)
        let raw = species.map { name -> GamePokemon in
            var pet = GamePokemon(species: name, level: level)
            pet.refreshLocalStats(random: &random)
            return pet
        }
        return try #require(LinkBattleParty.prepared(raw, rule: .single))
    }

    private let context = LinkBattleContext(battleID: UUID(), requester: UUID(), accepter: UUID(), rule: .single, size: .three)

    private func engine(_ requester: [GamePokemon], _ accepter: [GamePokemon], seed: UInt64 = 0xC0FFEE,
                        viewer: LinkBattleSide = .requester) -> LinkBattleEngine {
        LinkBattleEngine(context: context, requesterParty: requester, accepterParty: accepter, seed: seed, viewer: viewer)
    }

    @Test func twoEnginesWithTheSameInputsAgree() throws {
        let requester = try party(["Bulbasaur", "Pikachu", "Geodude"], seed: 1)
        let accepter = try party(["Charmander", "Squirtle", "Pidgey"], seed: 2)
        let mine = engine(requester, accepter, viewer: .requester)
        let theirs = engine(requester, accepter, viewer: .accepter)
        #expect(mine.digest == theirs.digest)
        #expect(mine.digest.count == 64)
        #expect(engine(requester, accepter, seed: 0xBEEF).game.battle?.localRandomState != mine.game.battle?.localRandomState)
    }

    @Test func theDigestIgnoresDisplayLanguage() throws {
        let requester = try party(["Bulbasaur", "Pikachu", "Geodude"], seed: 1)
        let accepter = try party(["Charmander", "Squirtle", "Pidgey"], seed: 2)
        let english = L10n.with(.english) { engine(requester, accepter) }
        let korean = L10n.with(.korean) { engine(requester, accepter) }
        #expect(english.game.battle?.log != korean.game.battle?.log)
        #expect(english.digest == korean.digest)
    }

    @Test func theDigestHasNoUnsortedCollections() throws {
        let requester = try party(["Bulbasaur", "Pikachu", "Geodude"], seed: 1)
        let accepter = try party(["Charmander", "Squirtle", "Pidgey"], seed: 2)
        let base = engine(requester, accepter).game
        let ids = (0..<24).map { _ in UUID() }
        func filled(_ order: [UUID], capacity: Int) -> TrainerGame {
            var game = base
            var sleep: [UUID: Int] = [:]; sleep.reserveCapacity(capacity)
            var participants: Set<UUID> = []; participants.reserveCapacity(capacity)
            var byOpponent: [UUID: Set<UUID>] = [:]; byOpponent.reserveCapacity(capacity)
            for (turns, id) in order.enumerated() {
                sleep[id] = ids.firstIndex(of: id)!
                participants.insert(id)
                byOpponent[id] = Set(order.prefix(turns + 1))
            }
            game.battle?.gym?.opponentSleepTurns = sleep
            game.battle?.experienceParticipantIDs = participants
            game.battle?.experienceAwardedOpponentIDs = participants
            game.battle?.experienceParticipantsByOpponent = byOpponent.mapValues { _ in Set(ids) }
            game.battle?.gym?.playerStatusConditions = Dictionary(uniqueKeysWithValues: order.map { ($0.uuidString, ["sleep": 1]) })
            return game
        }
        let forward = filled(ids, capacity: 0), backward = filled(ids.reversed(), capacity: 512)
        #expect(LinkBattleDigest.make(forward) == LinkBattleDigest.make(backward))
        #expect(LinkBattleDigest.make(forward) != LinkBattleDigest.make(base))
    }

    @Test func startingALinkBattleLeavesNoGymOrPrizeState() throws {
        let requester = try party(["Bulbasaur", "Pikachu", "Geodude"], seed: 1)
        let accepter = try party(["Charmander", "Squirtle", "Pidgey"], seed: 2)
        let game = L10n.with(.english) {
            LinkBattleEngine(context: context, requesterParty: requester, accepterParty: accepter,
                             seed: 9, viewer: .requester, opponentName: "Lyra").game
        }
        let battle = try #require(game.battle)
        #expect(battle.gym?.gymId == LinkBattleContext.gymID)
        #expect(battle.gym?.badge == nil && SpecialTrainer(rawValue: LinkBattleContext.gymID) == nil)
        #expect(battle.link == context)
        #expect(game.pokemon.map(\.id) == requester.map(\.id) && game.activeID == requester[0].id)
        #expect(battle.wild.id == accepter[0].id && battle.gym?.remainingOpponents.map(\.id) == accepter.dropFirst().map(\.id))
        #expect(battle.log == "Lyra sent out CHARMANDER!")
        #expect(GymBadge.allCases.allSatisfy { !battle.log.contains($0.leaderName) })
        #expect(game.money == TrainerGame().money && game.earnedGymBadges.isEmpty)
    }

    // MARK: Both sides choose (spec "양쪽 규칙은 같다")

    private func pet(_ species: String, moves: [Int], level: Int = 30, hp: Int? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        if let hp { pet.hp = hp }
        return pet
    }

    private let tackle = 33, splash = 150, explosion = 153, batonPass = 226, payDay = 6

    @Test func aTurnResolvesOnlyAfterBothSidesChoose() throws {
        let requester = try party(["Bulbasaur", "Pikachu", "Geodude"], seed: 1)
        let accepter = try party(["Charmander", "Squirtle", "Pidgey"], seed: 2)
        var mine = engine(requester, accepter, viewer: .requester)
        var theirs = engine(requester, accepter, viewer: .accepter)
        #expect(mine.awaiting == [.requester, .accepter] && mine.turn == 1 && mine.step == 0)
        let before = mine.digest
        #expect(mine.apply(.move(slot: 0), from: .requester) == nil)
        #expect(mine.awaiting == [.accepter] && mine.digest == before)
        let resolved = mine.apply(.move(slot: 0), from: .accepter)
        let steps = try #require(resolved)
        #expect(!steps.isEmpty && mine.digest != before)
        #expect(mine.awaiting == [.requester, .accepter] && mine.turn == 2 && mine.step == 0)
        // The accepter's app gets the same actions in the other order and lands on the same state.
        #expect(theirs.apply(.move(slot: 0), from: .accepter) == nil)
        #expect(theirs.apply(.move(slot: 0), from: .requester) != nil)
        #expect(theirs.digest == mine.digest)
    }

    @Test func theAccepterChoosesItsReplacementAfterFainting() throws {
        let requester = [try pet("Machamp", moves: [tackle], level: 60), try pet("Pikachu", moves: [tackle])]
        let accepter = [try pet("Pidgey", moves: [splash], level: 5, hp: 1), try pet("Rattata", moves: [splash]), try pet("Squirtle", moves: [splash])]
        var link = engine(requester, accepter)
        _ = link.apply(.move(slot: 0), from: .requester)
        #expect(link.apply(.move(slot: 0), from: .accepter) != nil)
        let battle = try #require(link.game.battle)
        #expect(link.awaiting == [.accepter] && link.step == 1 && link.outcome == nil)
        #expect(battle.wild.id == accepter[0].id && battle.wild.hp == 0)
        #expect(battle.gym?.remainingOpponents.map(\.id) == [accepter[1].id, accepter[2].id])
        #expect(link.apply(.replacement(accepter[0].id), from: .accepter) == nil)
        #expect(link.apply(.replacement(requester[1].id), from: .requester) == nil)
        let resolved = link.apply(.replacement(accepter[2].id), from: .accepter)
        let steps = try #require(resolved)
        #expect(steps.contains { $0.pokemonTransition?.kind == .sendOut })
        #expect(link.game.battle?.wild.id == accepter[2].id)
        #expect(link.game.battle?.gym?.remainingOpponents.map(\.id) == [accepter[1].id])
        #expect(link.awaiting == [.requester, .accepter] && link.turn == 2)
    }

    @Test func bothSidesChooseAfterADoubleKnockout() throws {
        let requester = [try pet("Geodude", moves: [explosion], level: 40), try pet("Pikachu", moves: [tackle])]
        let accepter = [try pet("Pidgey", moves: [splash], hp: 1), try pet("Rattata", moves: [splash]), try pet("Squirtle", moves: [splash])]
        var link = engine(requester, accepter)
        _ = link.apply(.move(slot: 0), from: .accepter)
        #expect(link.apply(.move(slot: 0), from: .requester) != nil)
        #expect(link.game.active?.hp == 0 && link.game.battle?.wild.hp == 0)
        #expect(link.awaiting == [.requester, .accepter] && link.step == 1 && link.outcome == nil)
        #expect(link.apply(.move(slot: 0), from: .requester) == nil)
        #expect(link.apply(.replacement(requester[1].id), from: .requester) == nil)
        #expect(link.awaiting == [.accepter])
        #expect(link.apply(.replacement(accepter[2].id), from: .accepter) != nil)
        #expect(link.game.activeID == requester[1].id && link.game.battle?.wild.id == accepter[2].id)
        #expect(link.awaiting == [.requester, .accepter] && link.turn == 2 && link.step == 0)
    }

    @Test func batonPassWaitsForTheAccepterToo() throws {
        let requester = [try pet("Snorlax", moves: [splash]), try pet("Pikachu", moves: [splash])]
        let accepter = [try pet("Jolteon", moves: [batonPass], level: 60), try pet("Rattata", moves: [splash]), try pet("Squirtle", moves: [splash])]
        var link = engine(requester, accepter)
        _ = link.apply(.move(slot: 0), from: .requester)
        #expect(link.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(link.awaiting == [.accepter] && link.game.battle?.wild.id == accepter[0].id)
        #expect(link.apply(.replacement(accepter[2].id), from: .accepter) != nil)
        #expect(link.game.battle?.wild.id == accepter[2].id)
        #expect(link.awaiting == [.requester, .accepter])

        let passer = [try pet("Jolteon", moves: [batonPass], level: 60), try pet("Pikachu", moves: [splash]), try pet("Raichu", moves: [splash])]
        var mirrored = engine(passer, [try pet("Snorlax", moves: [splash]), try pet("Rattata", moves: [splash])])
        _ = mirrored.apply(.move(slot: 0), from: .requester)
        #expect(mirrored.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(mirrored.awaiting == [.requester])
        #expect(mirrored.apply(.replacement(passer[2].id), from: .requester) != nil)
        #expect(mirrored.game.activeID == passer[2].id && mirrored.awaiting == [.requester, .accepter])
    }

    /// U-turn (subscript_0175_PivotMove) pauses for the user's side to pick who comes in; both apps agree.
    @Test func uTurnWaitsForTheUsersSideAndBothAppsAgree() throws {
        let uTurn = 369
        let requester = [try pet("Scyther", moves: [uTurn]), try pet("Pikachu", moves: [tackle]), try pet("Raichu", moves: [tackle])]
        let accepter = [try pet("Snorlax", moves: [tackle]), try pet("Rattata", moves: [splash])]
        var mine = engine(requester, accepter, viewer: .requester)
        var theirs = engine(requester, accepter, viewer: .accepter)
        _ = mine.apply(.move(slot: 0), from: .requester)
        #expect(mine.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(mine.awaiting == [.requester])
        #expect(mine.apply(.replacement(requester[2].id), from: .requester) != nil)
        #expect(mine.game.activeID == requester[2].id && mine.awaiting == [.requester, .accepter])

        _ = theirs.apply(.move(slot: 0), from: .accepter)
        _ = theirs.apply(.move(slot: 0), from: .requester)
        _ = theirs.apply(.replacement(requester[2].id), from: .requester)
        #expect(theirs.digest == mine.digest)

        // The accepter's U-turn waits for the accepter.
        var mirrored = engine([try pet("Snorlax", moves: [tackle]), try pet("Rattata", moves: [splash])],
                              [try pet("Scyther", moves: [uTurn]), try pet("Pikachu", moves: [tackle])])
        _ = mirrored.apply(.move(slot: 0), from: .requester)
        #expect(mirrored.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(mirrored.awaiting == [.accepter])
    }

    @Test func noExperienceMoneyOrPickupInALinkBattle() throws {
        var meowth = try pet("Meowth", moves: [payDay], level: 60)
        meowth.ability = GameAbility(catalogVersion: "test", dexNumber: 52, slot: 1, abilityId: 53, identifier: "pickup", displayName: "픽업", supported: true)
        let requester = [meowth]
        var win = engine(requester, [try pet("Pidgey", moves: [splash], level: 5, hp: 1)])
        let money = win.game.money, experience = win.game.pokemon.map(\.progression)
        _ = win.apply(.move(slot: 0), from: .requester)
        #expect(win.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(win.outcome == .win && win.awaiting.isEmpty)
        #expect(win.game.money == money && win.game.pokemon.map(\.progression) == experience)
        #expect(win.game.pokemon.allSatisfy { $0.heldItem == nil && $0.learning?.pending.isEmpty != false })

        var loss = engine([try pet("Pidgey", moves: [splash], level: 5, hp: 1)], [try pet("Machamp", moves: [tackle], level: 60)])
        let lossMoney = loss.game.money
        _ = loss.apply(.move(slot: 0), from: .requester)
        #expect(loss.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(loss.outcome == .loss && loss.game.money == lossMoney)
    }

    @Test func bagCaptureAndRunAreRefused() throws {
        let requester = try party(["Bulbasaur", "Pikachu", "Geodude"], seed: 1)
        var game = engine(requester, try party(["Charmander", "Squirtle", "Pidgey"], seed: 2)).game
        game.inventory.add(.pokeBall); game.inventory.add(.potion)
        game.pokemon[0].hp -= 5
        let before = game
        for command: GameCommand in [.capture(ball: .pokeBall), .useItem(.potion, on: nil, moveSlot: nil), .runAway] {
            game.performLocalCommand(command, now: Date(timeIntervalSince1970: 0), seed: 1)
            #expect(game == before)
        }
    }

    @Test func lastPokemonsFaintingTogetherIsADraw() throws {
        var link = engine([try pet("Geodude", moves: [explosion], level: 40)], [try pet("Pidgey", moves: [splash], hp: 1)])
        _ = link.apply(.move(slot: 0), from: .requester)
        #expect(link.apply(.move(slot: 0), from: .accepter) != nil)
        #expect(link.outcome == .draw && link.awaiting.isEmpty)
        #expect(link.apply(.move(slot: 0), from: .requester) == nil)
    }

    @Test func invalidActionsChangeNothing() throws {
        let requester = [try pet("Machamp", moves: [tackle], level: 60), try pet("Pikachu", moves: [tackle])]
        let accepter = [try pet("Pidgey", moves: [splash], level: 5, hp: 1), try pet("Rattata", moves: [splash])]
        var link = engine(requester, accepter)
        let start = link.digest
        let invalid: [(BattleLinkAction, LinkBattleSide)] = [
            (.move(slot: 7), .requester), (.move(slot: -1), .accepter), (.switchTo(UUID()), .requester),
            (.switchTo(requester[0].id), .requester), (.switchTo(accepter[0].id), .accepter),
            (.switchTo(requester[1].id), .accepter), (.replacement(requester[1].id), .requester),
        ]
        for (action, side) in invalid {
            #expect(link.apply(action, from: side) == nil)
            #expect(link.digest == start && link.awaiting == [.requester, .accepter])
        }
        _ = link.apply(.move(slot: 0), from: .requester)
        #expect(link.apply(.move(slot: 0), from: .requester) == nil)
        #expect(link.apply(.move(slot: 0), from: .accepter) != nil)
        let paused = link.digest
        for (action, side) in [(BattleLinkAction.move(slot: 0), LinkBattleSide.accepter), (.switchTo(accepter[1].id), .accepter),
                               (.replacement(requester[1].id), .requester), (.replacement(UUID()), .accepter)] {
            #expect(link.apply(action, from: side) == nil)
            #expect(link.digest == paused && link.awaiting == [.accepter])
        }
    }

    @Test func theEngineKeepsTheOpeningSteps() throws {
        var intimidating = try pet("Gyarados", moves: [splash])
        intimidating.ability = GameAbility(catalogVersion: "test", dexNumber: 130, slot: 1, abilityId: 22, identifier: "intimidate", displayName: "위협", supported: true)
        let link = engine([intimidating], [try pet("Pidgey", moves: [splash])])
        #expect(!link.startSteps.isEmpty)
    }

    @Test func theAccepterMovesAndSwitchesAsReceived() throws {
        let requester = [try pet("Snorlax", moves: [splash])]
        let accepter = [try pet("Pidgey", moves: [splash, tackle]), try pet("Rattata", moves: [splash])]
        for (slot, hurts) in [(0, false), (1, true)] {
            var link = engine(requester, accepter)
            _ = link.apply(.move(slot: 0), from: .requester)
            #expect(link.apply(.move(slot: slot), from: .accepter) != nil)
            #expect((link.game.active!.hp < requester[0].hp) == hurts)
        }
        var switching = engine(requester, accepter)
        _ = switching.apply(.switchTo(accepter[1].id), from: .accepter)
        #expect(switching.apply(.move(slot: 0), from: .requester) != nil)
        #expect(switching.game.battle?.wild.id == accepter[1].id && switching.awaiting == [.requester, .accepter])
    }
}
