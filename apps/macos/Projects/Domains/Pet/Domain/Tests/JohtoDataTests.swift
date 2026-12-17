import Foundation
import Testing
@testable import PetDomain

/// Catalog data for #152-251 (docs/specs/2026-12-17-johto-generation.md). The species stay unreachable in this stage.
struct JohtoDataTests {
    private static let newMoveIDs: Set<Int> = [117, 149, 166, 167, 169, 177, 178, 186, 190, 204, 208, 211, 215, 217, 220, 221,
                                               234, 237, 251, 273, 284, 311, 320, 336, 369, 373, 375, 377, 379, 413, 425, 466]
    private static let newAbilityIDs: Set<Int> = [3, 21, 23, 37, 40, 45, 55, 80, 81, 82, 94, 95, 105, 119]
    private let dex = Array(1...251)

    @Test func everyCatalogCoversTheNationalDexTo251() {
        #expect(LocalBattleCatalog.stats.species.map(\.dexNumber) == dex)
        #expect(LocalBattleCatalog.battle.species.map(\.dexNumber) == dex)
        #expect(Set(LocalBattleCatalog.abilities.species.keys) == Set(dex.map(String.init)))
        #expect(Set(LocalBattleCatalog.abilityMetadata.genderRates.keys) == Set(dex.map(String.init)))
        #expect(BattleExperienceCatalog.definition.species.map(\.dexNumber) == dex)
        #expect(LocalAdvancedDamageEffects.data.weights.count == 252)
        #expect(dex.allSatisfy { GameText.species(dexNumber: $0, language: .english) != nil })
    }

    private struct AbilityDescriptions: Decodable { let descriptions: [String: String] }
    /// LocalMoveCatalog keeps #1-151 inline and takes #152-251 from this file.
    private struct Learnsets: Decodable {
        struct Species: Decodable { let dexNumber: Int; let learnset: [LocalMoveCatalog.Entry] }
        let species: [Species]
    }
    private let learnsets = try! BattleCatalogFile<Learnsets>("local-battle-v1").read().species

    @Test func everyLearnsetMoveAndAbilityIsDefined() throws {
        let moves = Set(LocalBattleCatalog.battle.moves.map(\.id))
        #expect(learnsets.allSatisfy { $0.learnset.allSatisfy { moves.contains($0.moveId) } })
        let abilities = Set(LocalBattleCatalog.abilities.abilities.map(\.id))
        #expect(LocalBattleCatalog.abilities.species.values.allSatisfy { $0.allSatisfy { abilities.contains($0.abilityId) } })
        let descriptions = try BattleCatalogFile<AbilityDescriptions>("local-ability-descriptions-ko").read().descriptions
        #expect(Set(descriptions.keys) == Set(abilities.map(String.init)))
    }

    /// `supported` is in the JSON but not decoded by the app.
    private struct MoveSupport: Decodable {
        struct Move: Decodable { let id: Int; let supported: Bool }
        let moves: [Move]
    }

    @Test func newMovesAndAbilitiesWaitForStageTwo() throws {
        // Tasks 4 and 5 implement these; the other 17 reuse existing handlers (JohtoMoveEffectsTests).
        let waiting = Self.newMoveIDs.subtracting(JohtoMoveEffectsTests.moveIDs)
        let added = LocalBattleCatalog.battle.moves.filter { waiting.contains($0.id) }
        #expect(added.count == 15 && added.allSatisfy { $0.handler == "unsupported" })
        let support = try BattleCatalogFile<MoveSupport>("local-battle-v1").read().moves
        #expect(support.filter { waiting.contains($0.id) }.allSatisfy { !$0.supported })
        let abilities = LocalBattleCatalog.abilities.abilities.filter { Self.newAbilityIDs.contains($0.id) }
        #expect(abilities.count == 14 && abilities.allSatisfy { $0.effect == "UNSUPPORTED" })
        #expect(LocalBattleCatalog.battle.moves.count == 419)
        #expect(LocalBattleCatalog.abilities.abilities.count == 89)
    }

    @Test func johtoSamplesMatchTheOriginal() throws {
        let chikorita = try #require(LocalBattleCatalog.stats.species.first { $0.dexNumber == 152 })
        #expect(chikorita.name == "Chikorita" && chikorita.baseStats == [45, 49, 65, 49, 65, 45])
        #expect(LocalBattleCatalog.battle.species[247].types == ["rock", "dark"])
        #expect(LocalBattleCatalog.abilityMetadata.genderRates["242"] == 8)
        #expect(learnsets.first { $0.dexNumber == 201 }?.learnset.map(\.moveId) == [237])
    }

    @Test func johtoSpeciesResolveButStayOutOfEncounters() {
        #expect(KantoSpecies.catalog.map(\.dexNumber) == dex)
        #expect(KantoSpecies.catalog.map(\.name) == LocalBattleCatalog.stats.species.map(\.name))
        #expect(LocalBattleCatalog.encounters.species.allSatisfy { $0.dexNumber <= 151 })
        #expect(KantoSpecies.catalog.dropFirst(151).allSatisfy { $0.evolution == nil && $0.tradeEvolution == nil })
        #expect(LocalWildEvolution.nextForms.values.flatMap { $0 }.allSatisfy { $0.dex <= 151 })
    }

    @Test func everyLearnsetReachesTheMoveCatalog() {
        let app = LocalMoveCatalog.data.species
        #expect(app.map(\.dexNumber) == learnsets.map(\.dexNumber))
        for (species, source) in zip(app, learnsets) {
            #expect(species.learnset.map(\.moveId) == source.learnset.map(\.moveId), "dex \(species.dexNumber)")
            #expect(species.learnset.map(\.level) == source.learnset.map(\.level), "dex \(species.dexNumber)")
        }
        let known = Set(LocalMoveCatalog.data.moves.compactMap(\.moveId))
        #expect(app.allSatisfy { $0.learnset.allSatisfy { known.contains($0.moveId) } })
        let ids = LocalMoveCatalog.data.moves.compactMap(\.moveId)
        #expect(Array(ids.suffix(32)) == Self.newMoveIDs.sorted())
        #expect(Set(ids) == Set(LocalBattleCatalog.battle.moves.map(\.id)))
    }

    @Test func johtoPokemonGetLevelUpMovesStatsAndKoreanNames() {
        var chikorita = GamePokemon(species: "Chikorita", level: 10)
        var random = LocalBattleRandom(state: 1)
        chikorita.refreshLocalStats(random: &random)
        #expect(!chikorita.moves.isEmpty && chikorita.moves.allSatisfy { $0.moveId != nil })
        #expect(chikorita.serverStats?.dexNumber == 152)
        #expect(chikorita.ability != nil)
        #expect(PokemonDisplayName.name(for: "Chikorita", language: .korean) == "치코리타")
        #expect(PokemonDisplayName.name(for: "Celebi", language: .korean) == "세레비")
    }

    @Test func recentJohtoEncountersSurviveReload() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        game.recentWildSpecies = [152, 251, 252]
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.recentWildSpecies == [152, 251])
    }

    /// Within #1-151 the earlier-stage data adds nothing to the game's own evolutions: lineage through 151 is exactly
    /// what the level, trade and stone evolution tables reach.
    @Test func kantoLineageMatchesTheEvolutionTables() {
        var earlier: [Int: Int] = [:]
        for species in KantoSpecies.catalog { if let target = species.evolution?.targetDexNumber { earlier[target] = species.dexNumber } }
        for (from, to) in KantoSpecies.tradeEvolutions { earlier[to] = from }
        for routes in KantoSpecies.stoneEvolutions.values { for (from, to) in routes { earlier[to] = from } }
        for dex in 1...151 {
            var expected: Set<Int> = [dex]
            var current = dex
            while let parent = earlier[current], expected.insert(parent).inserted { current = parent }
            #expect(PokemonLegality.lineage(of: dex, through: 151) == expected, "dex \(dex)")
        }
    }

    @Test func evolvesFromCoversJohtoLines() {
        let expected: [Int: Int?] = [
            154: 153, 153: 152, 152: nil, 212: 123, 197: 133, 242: 113, 113: nil, 25: 172, 35: 173, 39: 174,
            106: 236, 107: 236, 237: 236, 124: 238, 125: 239, 126: 240, 169: 42, 42: 41, 186: 61, 61: 60,
            208: 95, 230: 117, 117: 116, 233: 137,
        ]
        for (dex, value) in expected { #expect(parent(of: dex) == value, "dex \(dex)") }
    }

    private func parent(of dex: Int) -> Int? {
        LocalBattleCatalog.stats.species.first { $0.dexNumber == dex }?.evolvesFrom
    }
}
