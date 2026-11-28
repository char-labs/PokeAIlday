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
}
