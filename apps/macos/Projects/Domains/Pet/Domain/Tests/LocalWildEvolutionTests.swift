import Foundation
import Testing
@testable import PetDomain

/// Spec 2026-12-11-wild-evolved-encounters. Not in HGSS: an app choice, so there is no original function to cite.
struct LocalWildEvolutionTests {
    private func outcomes(_ dex: Int, level: Int, badges: Int, draws: Int = 10_000) -> [LocalWildEvolution.Outcome: Int] {
        var counts: [LocalWildEvolution.Outcome: Int] = [:]
        for seed in 0..<UInt64(draws) {
            var random = LocalBattleRandom(state: seed)
            counts[LocalWildEvolution.evolve(dex, level: level, badges: badges, random: &random), default: 0] += 1
        }
        return counts
    }

    private func share(_ count: Int?, _ draws: Int = 10_000) -> Double { Double(count ?? 0) / Double(draws) }

    /// Spec 2026-12-15-wild-first-stage-variety item 1: 80% with no badge, two points more per badge.
    @Test func meowthBecomesPersianMoreOftenWithEachBadgeFromLevel28() {
        #expect(LocalWildEvolution.evolveShare(badges: 0) == 0.8)
        #expect(outcomes(52, level: 27, badges: 3) == [.species(52): 10_000])
        // Persian unlocks at three badges, so Meowth cannot evolve with fewer.
        #expect(outcomes(52, level: 28, badges: 2) == [.species(52): 10_000])
        for (badges, expected) in [(3, 0.86), (5, 0.90), (8, 0.96)] {
            let reached = outcomes(52, level: 28, badges: badges)
            #expect(Set(reached.keys) == [.species(52), .species(53)])
            #expect(abs(share(reached[.species(53)]) - expected) < 0.02, "badges \(badges)")
        }
    }

    @Test func caterpieAtLevel40ReachesButterfreeInTwoSteps() {
        let counts = outcomes(10, level: 40, badges: 3)  // 86% per step at three badges
        #expect(abs(share(counts[.species(12)]) - 0.7396) < 0.02)
        #expect(abs(share(counts[.species(11)]) - 0.1204) < 0.02)
        #expect(abs(share(counts[.species(10)]) - 0.14) < 0.02)
    }

    @Test func stoneAndTradeFormsWaitForLevel40AndTheirBadge() {
        // Graveler from Lv.25 (badge 2); Golem, a trade evolution, from Lv.40 and the seventh badge.
        #expect(outcomes(74, level: 39, badges: 8)[.species(76)] == nil)
        #expect(outcomes(74, level: 45, badges: 6)[.species(76)] == nil)
        let open = outcomes(74, level: 45, badges: 7)
        #expect(abs(share(open[.species(76)]) - 0.8836) < 0.02)  // 94% per step at seven badges
        // Pikachu to Raichu by Thunder Stone, from Lv.40.
        #expect(outcomes(25, level: 39, badges: 8) == [.species(25): 10_000])
        #expect(abs(share(outcomes(25, level: 40, badges: 8)[.species(26)]) - 0.96) < 0.02)
    }

    @Test func arcanineAndGyaradosStayRareAndTheirSourcesAreDrawnAgain() {
        for (source, level) in [(58, 40), (129, 20)] {
            let counts = outcomes(source, level: level, badges: 8)
            #expect(Set(counts.keys) == [.species(source), .drawAgain])
            #expect(abs(share(counts[.drawAgain]) - 0.96) < 0.02)
        }
        #expect(outcomes(129, level: 19, badges: 8) == [.species(129): 10_000])
    }

    @Test func rareAndExtraRareDrawsAreNeverChanged() throws {
        let game = try readyGame(levels: [60, 60, 60])
        for dex in [147, 133, 1, 148] { // Dratini, Eevee, Bulbasaur (R) and Dragonair (E).
            let entry = try #require(LocalBattleCatalog.encounters.species.first { $0.dexNumber == dex })
            for seed in UInt64(0)..<200 {
                var level = 60
                #expect(game.localWildEvolution(of: entry, level: &level, seed: seed) == dex)
            }
        }
    }

    /// An evolved extra-rare is never more common than the rarest common species or its own extra-rare draw,
    /// whichever is larger (spec 2026-12-15-wild-first-stage-variety item 5), and never more common than uncapped.
    @Test func evolvedExtraRaresStayAtOrBelowTheRarestCommon() throws {
        for (badges, level) in [(6, 41), (6, 45), (7, 45), (8, 55), (8, 70)] {
            var game = try readyGame(levels: [level, level, level])
            for badge in GymBadge.allCases.prefix(badges) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
            let capped = game.localWildShares(acceptance: game.localExtraRareAcceptance())
            let uncapped = game.localWildShares(acceptance: [:])
            let ceiling = try #require(capped.all.filter { LocalWildEvolution.category(of: $0.key) == "C" }.values.min())
            #expect(!capped.evolvedExtraRare.isEmpty)
            for dex in capped.evolvedExtraRare.keys {
                let drawn = (uncapped.all[dex] ?? 0) - (uncapped.evolvedExtraRare[dex] ?? 0)
                #expect((capped.all[dex] ?? 0) <= max(ceiling, drawn) + 1e-9, "badges \(badges) Lv.\(level) #\(dex)")
                #expect((capped.all[dex] ?? 0) <= (uncapped.all[dex] ?? 0) + 1e-9)
            }
            // Everything but the legendaries' 0.3% at eight badges.
            let legendary = Double(LocalBattleCatalog.encounters.tiers.first { $0.badgeCount == badges }?.basisPoints["L"] ?? 0) / 10_000
            #expect(abs(capped.all.values.reduce(0, +) - (1 - legendary)) < 1e-9)
        }
    }

    /// Eight badges, party Lv.55: the first stage falls below half, and the kept extra-rares stay at their share.
    @Test func generatedEncountersShiftTowardEvolvedForms() throws {
        var game = try readyGame(levels: [55, 55, 55])
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let previous = Dictionary(KantoSpecies.catalog.compactMap { species in
            species.evolution.map { ($0.targetDexNumber, species.dexNumber) }
        } + (KantoSpecies.tradeEvolutions.map { ($0.value, $0.key) })
          + KantoSpecies.stoneEvolutions.values.flatMap { $0.map { ($0.value, $0.key) } }, uniquingKeysWith: { first, _ in first })
        let draws = 5_000
        var firstStage = 0, kept = 0, evolvedExtraRares: [Int: Int] = [:]
        let evolvable = Set(game.localWildShares(acceptance: [:]).evolvedExtraRare.keys)
        for seed in 0..<UInt64(draws) {
            var copy = game
            copy.localWildEncountersSinceTrainer = 0
            let created = copy.createLocalEncounter(now: Date(), seed: seed)
            #expect(created)
            let dex = try #require(copy.pendingEncounter?.pokemon.serverStats?.dexNumber)
            if previous[dex] == nil && LocalWildEvolution.nextForms()[dex] != nil { firstStage += 1 }
            if LocalWildEvolution.keptRare.contains(dex) { kept += 1 }
            if evolvable.contains(dex) { evolvedExtraRares[dex, default: 0] += 1 }
        }
        #expect(share(firstStage, draws) < 0.5)
        // Each kept species is one of the 33 extra-rares sharing 6% at eight badges, about 0.18% each.
        #expect(share(kept, draws) < 0.006)
        // The rarest common species is about 0.33% here; an evolved extra-rare stays near it, not at 1.5%.
        #expect(evolvedExtraRares.values.allSatisfy { share($0, draws) < 0.006 })
    }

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
}
