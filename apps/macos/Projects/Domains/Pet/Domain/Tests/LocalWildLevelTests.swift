import Foundation
import Testing
@testable import PetDomain

struct LocalWildLevelTests {
    private func readyGame(levels: [Int]) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        let party = levels.map { GamePokemon(species: "Bulbasaur", level: $0) }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        json["encounterXP"] = TrainerGame.localEncounterCredits
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func newEncountersUseTheLowerMedianWindowAndKeepSpeciesFloors() throws {
        for levels in [[1], [5], [20], [100], [5, 20, 90], [5, 19, 21, 90]] {
            let sorted = levels.sorted()
            // Below Lv.25 everywhere, the whole window sits one level lower.
            let median = (sorted.count.isMultiple(of: 2)
                ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2])
                - (sorted.last! >= 25 ? 0 : 1)
            var observed = Set<Int>()
            for seed in UInt64(1)...100 {
                var game = try readyGame(levels: levels)
                let created = game.createLocalEncounter(now: Date(timeIntervalSince1970: 1_000_000), seed: seed)
                #expect(created)
                let wild = try #require(game.pendingEncounter?.pokemon)
                let dex = try #require(KantoSpecies.species(named: wild.name)?.dexNumber)
                let floor = try #require(LocalBattleCatalog.encounters.species.first { $0.dexNumber == dex }?.minimumLevel)
                let level = wild.progression.profile.level
                #expect(level >= max(floor, max(2, median - 2)))
                #expect(level <= max(floor, min(100, max(2, median + 1))))
                observed.insert(level)
            }
            if levels == [20] { #expect(observed == Set(17...20)) }
            if levels == [5, 20, 90] { #expect(observed == Set(18...21)) }
        }
    }

    @Test func aLevel25PokemonInAPCBoxKeepsTheRegularWindow() throws {
        var observed = Set<Int>()
        for seed in UInt64(1)...100 {
            var game = try readyGame(levels: [20, 25])
            let depositError = game.deposit(partyIndex: 1, toBox: 0)
            let created = game.createLocalEncounter(now: Date(timeIntervalSince1970: 1_000_000), seed: seed)
            #expect(depositError == nil && created)
            observed.insert(try #require(game.pendingEncounter?.pokemon.progression.profile.level))
        }
        #expect(observed.min() == 18 && observed.max() == 21)
    }

    @Test func aPendingEncounterIsNotRegenerated() throws {
        var game = try readyGame(levels: [20])
        let now = Date(timeIntervalSince1970: 1_000_000)
        let created = game.createLocalEncounter(now: now, seed: 1)
        #expect(created)
        let existing = try #require(game.pendingEncounter)
        let recreated = game.createLocalEncounter(now: now.addingTimeInterval(300), seed: 100)
        #expect(!recreated)
        #expect(game.pendingEncounter == existing)
    }

    @Test func shinyRollIsSeededAndSurvivesEncounterCaptureAndPCStorage() throws {
        let source = try readyGame(levels: [20])
        var game = source, ordinary = source
        let now = Date(timeIntervalSince1970: 1_000_000)
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let shinyCreated = game.createLocalEncounter(now: now, seed: 1_245)
        let regularCreated = ordinary.createLocalEncounter(now: now, seed: 1_246)
        #expect(shinyCreated && regularCreated)
        let encountered = try #require(game.pendingEncounter?.pokemon)
        let regular = try #require(ordinary.pendingEncounter?.pokemon)
        #expect(encountered.isShiny)
        #expect(!regular.isShiny)
        #expect(!source.pokemon[0].isShiny)
        let legacy = try decoder.decode(GamePokemon.self, from: encoder.encode(regular))
        #expect(!legacy.isShiny)
        #expect(PokemonDisplayName.markedName(of: encountered).hasPrefix("★ "))
        #expect(L10n.with(.korean) { PokemonDisplayName.wildAnnouncement(for: encountered).contains("색이 다른") })
        #expect(L10n.with(.english) { PokemonDisplayName.wildAnnouncement(for: encountered).contains("wild shiny") })

        game = try decoder.decode(TrainerGame.self, from: encoder.encode(game))
        let recreated = game.createLocalEncounter(now: now, seed: 1_246)
        #expect(!recreated)
        #expect(game.pendingEncounter?.pokemon == encountered)
        let ball = InventoryItem.pokeBall
        let catchSeed = try #require((0..<256).first { seed in
            CapturePolicy.resolve(currentHP: encountered.hp, maxHP: encountered.maxHP,
                baseCatchRate: encountered.baseCatchRate, ball: ball,
                status: encountered.status, seed: "\(seed):1:\(ball.rawValue)").success
        })
        game.performLocalCommand(.startBattle, now: now, seed: UInt64(catchSeed))
        #expect(game.battle?.wild == encountered)
        game.performLocalCommand(.capture(ball: ball), now: now)
        #expect(game.battle == nil && game.pokemon.last?.id == encountered.id)
        #expect(game.pokemon.last?.isShiny == true)
        let deposited = game.deposit(partyIndex: 1, toBox: 0)
        #expect(deposited == nil)
        let saved = try decoder.decode(TrainerGame.self, from: encoder.encode(game))
        #expect(saved.pokemon(at: .box(0, 0))?.id == encountered.id)
        #expect(saved.pokemon(at: .box(0, 0))?.isShiny == true)
    }
}
