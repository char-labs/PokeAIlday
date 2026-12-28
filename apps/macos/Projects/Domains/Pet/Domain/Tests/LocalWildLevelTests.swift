import Foundation
import Testing
@testable import PetDomain

struct LocalWildLevelTests {
    @Test func uniqueSpeciesHaveExactSharesPerTenThousandEncounters() throws {
        // Lv.70 so that every legendary floor (Mewtwo Lv.70) is inside the wild window.
        var game = try readyGame(levels: [70, 70, 70])
        func shares(_ game: TrainerGame) -> [Int: Int] {
            var counts: [Int: Int] = [:]
            for roll in 0..<10_000 {
                if let selected = game.localUniqueEncounter(for: roll) { counts[selected.dexNumber, default: 0] += 1 }
            }
            return counts
        }
        for badge in GymBadge.allCases.prefix(7) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        game.legendaryEncounterCount = 39
        #expect(shares(game).isEmpty)
        game.applyGymBattleResult(.init(badge: .earth, outcome: .victory))
        let birds = [144: 8, 145: 8, 146: 8]
        for defeated in [[], ["green"], ["red"]] {
            game.defeatedSpecialTrainers = defeated
            #expect(shares(game) == birds.merging([151: 1]) { $1 })
        }
        game.defeatedSpecialTrainers = ["green", "red"]
        game.caughtSpecies += [144, 145, 146, 150, 151]
        #expect(shares(game) == [144: 8, 145: 8, 146: 8, 150: 5, 151: 1])
        game.pokemon.append(GamePokemon(species: "Articuno", level: 50))
        game.storage.boxes[17].slots[29] = GamePokemon(species: "Mewtwo", level: 70)
        #expect(shares(game) == [145: 8, 146: 8, 151: 1])
        game.storage.boxes[17].slots[29] = nil
        #expect(shares(game)[150] == 5)
        // Exercise real wild generation for each reserved slot and a blocked species' fallback.
        var seen = Set<Int>()
        for seed in UInt64(0)..<100_000 {
            var rng = LocalBattleRandom(state: seed)
            let roll = rng.next(10_000)
            guard roll >= 9_970, seen.insert(roll).inserted else { continue }
            var copy = game
            let created = copy.createLocalEncounter(now: Date(), seed: seed)
            #expect(created)
            let dex = try #require(copy.pendingEncounter?.pokemon.serverStats?.dexNumber)
            if let target = game.localUniqueEncounter(for: roll) {
                #expect(dex == target.dexNumber)
                if let fixed = [150: 70, 151: 50][dex] { #expect(copy.pendingEncounter?.pokemon.progression.profile.level == fixed) }
            }
            else { #expect(![144, 145, 146, 150, 151].contains(dex)) }
            if seen.count == 30 { break }
        }
        #expect(seen.count == 30)
        var ordinary = game
        _ = ordinary.createLocalEncounter(now: Date(), seed: 1)
        #expect(![144, 145, 146, 150, 151].contains(try #require(ordinary.pendingEncounter?.pokemon.serverStats?.dexNumber)))
    }

    @Test func chanseyAndKangaskhanFirstAppearAfterTheFifthBadge() throws {
        var game = try readyGame(levels: [25])
        for badge in GymBadge.allCases.prefix(4) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        // Both seeds roll the top 0.5% of the tier, choosing opposite halves of the fifth badge's rarest pool.
        let encounters: [(UInt64, String)] = [(399, "Chansey"), (274, "Kangaskhan")]
        for badgeCount in [4, 5] {
            if badgeCount == 5 { game.applyGymBattleResult(.init(badge: .soul, outcome: .victory)) }
            for (seed, expected) in encounters {
                var copy = game
                let created = copy.createLocalEncounter(now: Date(), seed: seed, johto: false)
                #expect(created)
                let name = try #require(copy.pendingEncounter?.pokemon.name)
                if badgeCount == 5 { #expect(name == expected) }
                else { #expect(!["Chansey", "Kangaskhan"].contains(name)) }
            }
        }
    }

    @Test(arguments: [false, true]) func extraRareOddsStayBelowEveryUnlockedLowerRarityWithEachFieldAbility(johto: Bool) throws {
        let catalog = LocalBattleCatalog.encounters
        let types = Dictionary(uniqueKeysWithValues: LocalBattleCatalog.battle.species.map { ($0.dexNumber, $0.types) })
        for (badges, johtoBadges) in JohtoEncounterRates.states {
            let tier = try #require(catalog.tiers.first { $0.badgeCount == badges })
            let unlocked = LocalBattleCatalog.encounterSpecies(johto: johto).filter {
                LocalBattleCatalog.isOpen($0, badges: badges, johtoBadges: johtoBadges)
            }
            for favoredType in ["", "electric", "steel"] {
                var highestExtraRare = 0.0
                var lowestOther = Double.infinity
                for category in ["C", "U", "R", "E"] {
                    let group = unlocked.filter { $0.category == category }
                    let points = tier.basisPoints[category, default: 0]
                    guard points > 0 else { continue }
                    #expect(!group.isEmpty)
                    let weight = Double(group.reduce(0) { $0 + $1.weight })
                    let favored = group.filter { types[$0.dexNumber]?.contains(favoredType) == true }
                    let favoredWeight = Double(favored.reduce(0) { $0 + $1.weight })
                    for species in group {
                        let ordinary = Double(points * species.weight) / weight
                        let boosted = favored.contains { $0.dexNumber == species.dexNumber }
                            ? Double(points * species.weight) / favoredWeight : 0
                        let policy = LocalBattleCatalog.fieldEncounterBias(johto: johto, maximumLevel: 100, badges: badges, johtoBadges: johtoBadges)[favoredType]
                        let strength = Double(policy?.preference[category] ?? 500_000) / Double(LocalBattleCatalog.acceptanceScale)
                        let odds = favored.isEmpty ? ordinary : ordinary + strength * (boosted - ordinary)
                        if category == "E" {
                            let acceptance = policy?.extraRareAcceptance[species.dexNumber]
                            let actual = odds * Double(acceptance ?? LocalBattleCatalog.acceptanceScale) / Double(LocalBattleCatalog.acceptanceScale)
                            highestExtraRare = max(highestExtraRare, actual)
                            // Without a lead the cap already trims this row (Johto: Kanto 8 + Johto 5), so Static cannot raise it.
                            let trimmed = LocalBattleCatalog.fieldEncounterBias(johto: johto, maximumLevel: 100, badges: badges,
                                                                                johtoBadges: johtoBadges)[""]?.extraRareAcceptance[species.dexNumber] != nil
                            if favoredType == "electric" && types[species.dexNumber]?.contains("electric") == true && !trimmed {
                                #expect(actual >= ordinary)
                                #expect(actual > ordinary || favored.count == group.count)
                            }
                        } else {
                            if favoredType == "electric" && types[species.dexNumber]?.contains("electric") == true { #expect(odds >= ordinary) }
                            lowestOther = min(lowestOther, odds)
                            #expect(points >= tier.basisPoints["E", default: 0])
                        }
                    }
                }
                #expect(highestExtraRare <= lowestOther)
            }
        }
    }

    @Test func staticKeepsTheExtraRareGroupWhenElectricExtrasAreUnlocked() throws {
        var game = try readyGame(levels: [25])
        game.pokemon[0] = GamePokemon(species: "Pikachu", level: 25)
        game.pokemon[0].ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 25, slot: 1,
                                        abilityId: 9, identifier: "static", displayName: "정전기", supported: true)
        for badge in GymBadge.allCases.prefix(6) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        // The first two draws keep the full pool. The latter two select the electric subset.
        for (seed, expectedDex) in [(UInt64(33), 134), (38, 121), (903, 135), (3283, 26)] {
            var copy = game
            let created = copy.createLocalEncounter(now: Date(), seed: seed, johto: false)
            #expect(created)
            let dex = try #require(copy.pendingEncounter?.pokemon.serverStats?.dexNumber)
            #expect(dex == expectedDex)
        }
    }

    @Test func typeAttractionUsesFirstSlotEvenWhenFainted() throws {
        func encounters(_ party: TrainerGame) throws -> [String] {
            try (1...32).map { seed in
                var game = party
                let created = game.createLocalEncounter(now: Date(), seed: UInt64(seed))
                #expect(created)
                return try #require(game.pendingEncounter?.pokemon.name)
            }
        }
        var game = try readyGame(levels: [25, 25])
        for badge in GymBadge.allCases.prefix(6) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let baseline = try encounters(game)
        for (ability, id, dex) in [("static", 9, 25), ("magnet-pull", 42, 81)] {
            var copy = game
            copy.pokemon[0].ability = .init(catalogVersion: "local-abilities-v1", dexNumber: dex, slot: 1,
                                            abilityId: id, identifier: ability, displayName: ability, supported: true)
            let favored = try encounters(copy)
            #expect(favored != baseline)
            copy.pokemon[0].hp = 0
            copy.settleLead()
            #expect(copy.active?.id == copy.pokemon[1].id)
            #expect(try encounters(copy) == favored)
            copy.pokemon[1].ability = copy.pokemon[0].ability
            copy.pokemon[0].ability = nil
            #expect(try encounters(copy) == baseline)
        }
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
                let floor = try #require(LocalBattleCatalog.encounterSpecies().first { $0.dexNumber == dex }?.minimumLevel)
                let level = wild.progression.profile.level
                #expect(level >= max(floor, max(2, median - 2)))
                #expect(level <= max(floor, min(100, max(2, median + 1))))
                observed.insert(level)
            }
            if levels == [20] { #expect(observed == Set(17...20)) }
            if levels == [5, 20, 90] { #expect(observed == Set(18...21)) }
        }
    }

    /// Spec 2026-11-29-wild-level-range-candidates: report — a Lv.42 Rhydon appeared beside a party whose window was
    /// Lv.29–32. A species whose floor is above the window is no longer a candidate, legendaries included.
    @Test func speciesAboveTheWindowAreNotCandidates() throws {
        var game = try readyGame(levels: [29, 30, 30, 33, 35])
        for badge in GymBadge.allCases.prefix(5) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        #expect(game.localWildLevelRange == 28...31)
        for seed in UInt64(1)...3000 {
            var copy = game
            let created = copy.createLocalEncounter(now: Date(timeIntervalSince1970: 1_000_000), seed: seed)
            #expect(created)
            let wild = try #require(copy.pendingEncounter?.pokemon)
            #expect(wild.progression.profile.level <= 31, "\(wild.name) Lv.\(wild.progression.profile.level)")
            #expect(wild.name != "Rhydon")
        }
        // Spec 2026-12-28-legendary-encounter-conditions: with the eighth badge a Lv.50 median meets the birds and Mew,
        // a Lv.49 one only the birds, and Mewtwo waits for a Lv.70 window with Green and Red beaten.
        var legends = try readyGame(levels: [50])
        for badge in GymBadge.allCases { legends.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        func uniques(_ game: TrainerGame) -> Set<Int> { Set((9_900..<10_000).compactMap { game.localUniqueEncounter(for: $0)?.dexNumber }) }
        #expect(uniques(legends) == [144, 145, 146, 151])
        legends.pokemon[0] = GamePokemon(species: "Bulbasaur", level: 49)
        #expect(uniques(legends) == [144, 145, 146])
        legends.pokemon[0] = GamePokemon(species: "Bulbasaur", level: 70)
        #expect(uniques(legends) == [144, 145, 146, 151])
        legends.defeatedSpecialTrainers = ["green", "red"]
        #expect(uniques(legends) == [144, 145, 146, 150, 151])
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
        // HGSS prints the same encounter line for a shiny Pokémon (msg_0197_00965).
        L10n.with(.korean) {
            #expect(PokemonDisplayName.wildAnnouncement(for: encountered)
                == L10n.t("야생 {pokemon|이/가} 나타났다!", ["pokemon": PokemonDisplayName.name(of: encountered)]))
        }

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
