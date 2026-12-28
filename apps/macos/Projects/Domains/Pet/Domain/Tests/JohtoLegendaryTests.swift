import Foundation
import Testing
@testable import PetDomain

/// Johto stage 4 Task 3 (docs/plans/2026-12-18-johto-stage4-encounters.md): spec 2026-12-17-johto-generation section 8.
/// User decision 2026-12-18: Lugia, Ho-Oh and Celebi follow the Kanto five's rules (never again once caught, not while
/// owned in the party, a box or an unsettled trade, one per species by trade, the ball is kept for a duplicate).
struct JohtoLegendaryTests {
    /// Slots out of 10,000: Lugia and Ho-Oh like Mewtwo (0.05%), Celebi like Mew (0.01%).
    private static let slots = [249: 5, 250: 5, 251: 1]

    /// Every Kanto and Johto badge and a Lv.70 window (Celebi's floor, as Mewtwo). Roamers already caught, so they stay out.
    private func game(defeated: [String] = ["green", "red"], level: Int = 70, johtoBadges: Int = 8) throws -> TrainerGame {
        var game = try JohtoEncounterFingerprint.readyGame(levels: [level, level, level])
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(johtoBadges).map { .init(badge: $0, earnedAt: .distantPast) }
        game.defeatedSpecialTrainers = defeated
        game.wildCaughtUniqueSpecies = Set(TrainerGame.roamingLegendDex)
        return game
    }

    private func shares(_ game: TrainerGame) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for roll in 0..<10_000 {
            if let entry = game.localUniqueEncounter(for: roll, in: LocalBattleCatalog.johtoUniqueEncounters) {
                counts[entry.dexNumber, default: 0] += 1
            }
        }
        return counts
    }

    private func encounter(_ game: TrainerGame, seed: UInt64, johto: Bool = true) -> GamePokemon? {
        var copy = game
        copy.localWildEncountersSinceTrainer = 0
        _ = copy.createLocalEncounter(now: Date(), seed: seed, johto: johto)
        return copy.pendingEncounter?.pokemon
    }

    /// The first seed whose own legend roll meets `dex` and whose tier roll is not a Kanto legend slot.
    private func seed(meeting dex: Int, in game: TrainerGame) throws -> UInt64 {
        let seed = (UInt64(0)..<2_000_000).first { seed in
            var tier = LocalBattleRandom(state: seed)
            return tier.next(10_000) < 9_970 && game.localJohtoUniqueEncounter(seed: seed)?.dexNumber == dex
        }
        return try #require(seed)
    }

    /// Spec 2026-12-28-legendary-encounter-conditions: Lugia and Ho-Oh need the eighth Johto badge and a Lv.50 median, not Green and Red.
    @Test func lugiaAndHoOhOpenWithTheEighthJohtoBadgeAndAMedianOf50() throws {
        let birds = [249: 5, 250: 5]
        #expect(shares(try game(defeated: [], level: 50)) == birds)
        #expect(shares(try game(defeated: [], level: 50, johtoBadges: 7)).isEmpty)
        // A Lv.49 median reaches Lv.50 in its window, but the median itself must be 50.
        #expect(shares(try game(defeated: [], level: 49)).isEmpty)
        for level in [50, 70, 100] {
            let game = try game(defeated: [], level: level)
            for dex in birds.keys {
                let wild = try #require(encounter(game, seed: try seed(meeting: dex, in: game)))
                #expect(wild.serverStats?.dexNumber == dex)
                #expect(wild.progression.profile.level == 50)
            }
        }
    }

    @Test func celebiStillWaitsForGreenAndRedAtLevel70() throws {
        for defeated in [[], ["green"], ["red"]] { #expect(shares(try game(defeated: defeated))[251] == nil) }
        #expect(shares(try game()) == Self.slots)
        #expect(shares(try game(johtoBadges: 0)) == [251: 1])
        // Below the Lv.70 floor it waits, as Mewtwo does.
        #expect(shares(try game(level: 68))[251] == nil)
    }

    @Test func eachIsDrawnAtItsChanceThroughTheWildEncounter() throws {
        let game = try game()
        for (dex, _) in Self.slots {
            let seed = try seed(meeting: dex, in: game)
            let wild = try #require(encounter(game, seed: seed))
            #expect(wild.serverStats?.dexNumber == dex)
            #expect(dex == 251 ? wild.progression.profile.level >= 70 : wild.progression.profile.level == 50)
        }
        // Over 200,000 seeds: 0.05% is 100 (σ ≈ 10), 0.01% is 20 (σ ≈ 4.5); bounds are about three σ.
        var counts: [Int: Int] = [:]
        for seed in UInt64(0)..<200_000 { if let dex = game.localJohtoUniqueEncounter(seed: seed)?.dexNumber { counts[dex, default: 0] += 1 } }
        #expect((70...130).contains(counts[249, default: 0]) && (70...130).contains(counts[250, default: 0]), "\(counts)")
        #expect((7...34).contains(counts[251, default: 0]), "\(counts)")
    }

    /// One encounter is at most one legend: roamers first, then a Kanto legend slot of the tier roll, then these three.
    @Test func aKantoLegendSlotWinsOverTheJohtoRoll() throws {
        let game = try game()
        let seed = try #require((UInt64(0)..<5_000_000).first { seed in
            var tier = LocalBattleRandom(state: seed)
            return game.localUniqueEncounter(for: tier.next(10_000)) != nil && game.localJohtoUniqueEncounter(seed: seed) != nil
        })
        var tier = LocalBattleRandom(state: seed)
        let kanto = try #require(game.localUniqueEncounter(for: tier.next(10_000)))
        #expect(encounter(game, seed: seed)?.serverStats?.dexNumber == kanto.dexNumber)
    }

    @Test func johtoOffNeverDrawsThemAndKeepsTheKantoRules() throws {
        let game = try game()
        for (dex, _) in Self.slots {
            let seed = try seed(meeting: dex, in: game)
            #expect(encounter(game, seed: seed, johto: false)?.serverStats?.dexNumber != dex)
        }
        #expect(LocalBattleCatalog.uniqueSpeciesNames(johto: false) == LocalBattleCatalog.uniqueSpeciesNames)
        #expect(LocalBattleCatalog.uniqueSpeciesNames(johto: true).isSuperset(of: ["Lugia", "Ho-Oh", "Celebi"]))
        // The Kanto five keep their slots and chances.
        #expect(LocalBattleCatalog.uniqueEncounters.map(\.dexNumber) == [144, 145, 146, 150, 151])
        #expect(LocalBattleCatalog.encounters.tiers.first { $0.badgeCount == 8 }?.basisPoints["L"] == 30)
    }

    @Test func aCaughtOneNeverComesBack() throws {
        var game = try game()
        let lugia = try #require(encounter(game, seed: try seed(meeting: 249, in: game)))
        game.battle = BattleState(wild: lugia, log: "")
        game.inventory.add(.masterBall)
        game.performLocalCommand(.capture(ball: .masterBall), seed: 1)
        #expect(game.wildCaughtUniqueSpecies.contains(249))
        game.dismissNicknameOffer()
        let index = try #require(game.pokemon.firstIndex { $0.name == "Lugia" })
        #expect(game.release(at: .party(index)) == nil)
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(shares(loaded) == [250: 5, 251: 1])
        #expect(loaded.uniqueWildCaptureBlock(for: "Lugia", johto: true) == L10n.t("이미 직접 잡은 포켓몬이에요."))
    }

    @Test func notWhileOwnedInThePartyABoxOrAnUnsettledTrade() throws {
        var party = try game()
        party.pokemon.append(GamePokemon(species: "Ho-Oh", level: 70))
        #expect(shares(party) == [249: 5, 251: 1])
        var box = try game()
        box.storage.place(GamePokemon(species: "Celebi", level: 70), box: 3, slot: 5, now: Date())
        #expect(shares(box) == [249: 5, 250: 5])
        var trade = try game()
        trade.unsettledTrade = TradeRecord(id: UUID(), peer: UUID(), given: GamePokemon(species: "Lugia", level: 70), receivedID: UUID())
        #expect(shares(trade) == [250: 5, 251: 1])
    }

    @Test func tradeAllowsOnePerSpeciesAndADuplicateKeepsTheBall() throws {
        var game = try game()
        var random = LocalBattleRandom(state: 3)
        var first = GamePokemon(species: "Celebi", level: 70)
        first.refreshLocalStats(random: &random)
        var second = GamePokemon(species: "Celebi", level: 70)
        second.refreshLocalStats(random: &random)
        game.pokemon[1] = try #require(PokemonLegality.verified(first))
        #expect(game.tradeRejection(receiving: second, giving: game.pokemon[2].id, johto: true) == .alreadyOwned)
        #expect(game.tradeRejection(receiving: second, giving: game.pokemon[2].id, johto: false) == nil)
        #expect(game.tradeRejection(receiving: second, giving: game.pokemon[1].id, johto: true) == nil)

        // Received by trade while the wild one waits: the ball is kept.
        var waiting = try self.game()
        waiting.battle = BattleState(wild: second, log: "")
        waiting.pokemon.append(first)
        let balls = waiting.inventory.quantity(of: .pokeBall)
        waiting.performLocalCommand(.capture(ball: .pokeBall), seed: 1)
        #expect(waiting.inventory.quantity(of: .pokeBall) == balls)
        #expect(waiting.message == TradeRejection.alreadyOwned.message)
        #expect(!waiting.wildCaughtUniqueSpecies.contains(251))
    }

    /// A save from before the switch loads with all three open; a just-caught Lugia waiting for its nickname in a save
    /// without the history is recorded on load (switch on), like the Kanto five.
    @Test func oldSavesLoad() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(try game())) as? [String: Any])
        json.removeValue(forKey: "wildCaughtUniqueSpecies")
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(shares(old) == Self.slots)

        var caught = try game()
        caught.battle = BattleState(wild: GamePokemon(species: "Lugia", level: 70), log: "")
        caught.inventory.add(.masterBall)
        caught.performLocalCommand(.capture(ball: .masterBall), seed: 1)
        #expect(caught.nicknameOfferID != nil)
        var legacy = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(caught)) as? [String: Any])
        legacy.removeValue(forKey: "wildCaughtUniqueSpecies")
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(loaded.wildCaughtUniqueSpecies.contains(249) == JohtoRelease.isEnabled)
        #expect(loaded.holdsJohtoData)
    }
}
