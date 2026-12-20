import Foundation
import Testing
@testable import PetDomain

/// Johto stage 4 Task 2 (docs/plans/2026-12-18-johto-stage4-encounters.md): spec 2026-12-17-johto-generation section 8.
/// HGSS: `Save_CreateRoamerByID` (Lv.40), `initRoamingWildmon` (saved HP and status), `ov02_BattleExit_HandleRoamerAction`
/// (caught: gone; fainted: removed until recreated; otherwise HP and status kept), `BattleControllerPlayer_CalcExecutionOrder`
/// (a chosen move goes before the wild side's run).
struct JohtoRoamingLegendTests {
    private static let roamers = TrainerGame.roamingLegendDex

    private func game(badges: Int, levels: [Int] = [50, 50, 50]) throws -> TrainerGame {
        var game = try JohtoEncounterFingerprint.readyGame(levels: levels)
        for badge in GymBadge.allCases.prefix(badges) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        return game
    }

    private func encounter(_ game: TrainerGame, seed: UInt64, johto: Bool = true) -> TrainerGame {
        var copy = game
        copy.localWildEncountersSinceTrainer = 0
        copy.encounterXP = TrainerGame.localEncounterCredits
        copy.lastResolvedAt = nil
        _ = copy.createLocalEncounter(now: Date(), seed: seed, johto: johto)
        return copy
    }

    private func dex(_ game: TrainerGame) -> Int? { game.pendingEncounter?.pokemon.serverStats?.dexNumber }

    /// A game waiting on the first roamer the seeds give, and that roamer's dex.
    private func meetRoamer(_ game: TrainerGame, wanted: Int? = nil) throws -> (TrainerGame, Int) {
        // The roamer draw is cheap and comes first, so only the seed that meets one runs the whole encounter.
        for seed in UInt64(0)..<30_000 {
            var probe = game
            guard let found = probe.drawRoamingLegend(seed: seed)?.serverStats?.dexNumber, wanted.map({ $0 == found }) ?? true else { continue }
            let met = encounter(game, seed: seed)
            if dex(met) == found { return (met, found) }
        }
        throw RoamerTestError.noRoamer
    }

    private enum RoamerTestError: Error { case noRoamer }

    @Test func noRoamerBeforeTheEighthKantoBadgeOrWithJohtoOff() throws {
        let seven = try game(badges: 7)
        let eight = try game(badges: 8)
        for dex in Self.roamers {
            #expect(seven.roamingLegendChance(of: dex) == 0)
            #expect(eight.roamingLegendChance(of: dex) == TrainerGame.roamingChanceUnmet)
        }
        for seed in UInt64(0)..<300 {
            #expect(!Self.roamers.contains(dex(encounter(seven, seed: seed)) ?? 0))
            #expect(!Self.roamers.contains(dex(encounter(eight, seed: seed, johto: false)) ?? 0))
        }
    }

    @Test func eachRoamerIsPointThreePercentThenPointFiveOnceMet() throws {
        var game = try game(badges: 8)
        func counts(_ game: TrainerGame) -> [Int: Int] {
            var result: [Int: Int] = [:]
            for seed in UInt64(0)..<100_000 {
                var copy = game
                if let found = copy.drawRoamingLegend(seed: seed)?.serverStats?.dexNumber { result[found, default: 0] += 1 }
            }
            return result
        }
        // 0.3% of 100,000 is 300 (σ ≈ 17), 0.5% is 500 (σ ≈ 22); bounds are about three σ.
        let unmet = counts(game)
        for dex in Self.roamers { #expect((250...350).contains(unmet[dex, default: 0]), "unmet \(unmet)") }
        for dex in Self.roamers {
            game = try meetRoamer(game, wanted: dex).0
            game.pendingEncounter = nil
        }
        for dex in Self.roamers { #expect(game.roamingLegendChance(of: dex) == TrainerGame.roamingChanceMet) }
        let met = counts(game)
        for dex in Self.roamers { #expect((433...567).contains(met[dex, default: 0]), "met \(met)") }
    }

    @Test func aMetRoamerKeepsItsLevelAndIsTheSamePokemon() throws {
        let (met, dex) = try meetRoamer(try game(badges: 8))
        let first = try #require(met.pendingEncounter?.pokemon)
        #expect(first.progression.profile.level >= TrainerGame.roamingLegendMinimumLevel)
        var again = met
        again.pendingEncounter = nil
        let (second, _) = try meetRoamer(again, wanted: dex)
        #expect(second.pendingEncounter?.pokemon == first)
    }

    @Test func fleesAfterThePlayersMoveOnTheFirstTurnAndKeepsItsHPAndStatus() throws {
        let (met, dex) = try meetRoamer(try game(badges: 8))
        var fled: TrainerGame?
        for seed in UInt64(0)..<40 {
            var game = met
            game.performLocalCommand(.startBattle, seed: seed)
            game.battle?.wild.status = .paralysis
            // The save in the middle of the battle keeps the roamer's first-turn run.
            game = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
            let slot = try #require(game.active?.moves.firstIndex { $0.power > 0 })
            game.performLocalCommand(.strike(slot: slot), seed: seed)
            if game.battle == nil, let saved = game.roamingLegends.first(where: { $0.serverStats?.dexNumber == dex }), saved.hp < saved.maxHP {
                fled = game; break
            }
        }
        let game = try #require(fled)
        #expect(game.message.contains("도망쳤다") || game.message.contains("fled"), "\(game.message)")
        let saved = try #require(game.roamingLegends.first { $0.serverStats?.dexNumber == dex })
        #expect(saved.status == .paralysis)
        #expect(game.roamingLegendChance(of: dex) == TrainerGame.roamingChanceMet)

        // Saved and loaded, then met again with the same HP and status.
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(loaded.roamingLegends == game.roamingLegends)
        let (again, _) = try meetRoamer(loaded, wanted: dex)
        #expect(again.pendingEncounter?.pokemon.hp == saved.hp)
        #expect(again.pendingEncounter?.pokemon.status == .paralysis)
    }

    @Test func aTrappedRoamerStaysAndOnlyTriesOnTheFirstTurn() throws {
        let (met, dex) = try meetRoamer(try game(badges: 8))
        let shadowTag = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: 23,
                                    identifier: "shadow-tag", displayName: "그림자밟기", supported: true)
        var checked = false
        for seed in UInt64(0)..<20 where !checked {
            var game = met
            let lead = try #require(game.pokemon.firstIndex { $0.id == game.activeID })
            // Lv.100 so the lead outlasts two of the roamer's turns.
            game.pokemon[lead] = GamePokemon(species: "Bulbasaur", level: 100)
            var random = LocalBattleRandom(state: seed)
            game.pokemon[lead].refreshLocalStats(random: &random)
            game.pokemon[lead].ability = shadowTag
            game.activeID = game.pokemon[lead].id
            game.performLocalCommand(.startBattle, seed: seed)
            #expect(game.battle?.opponentConditions?[LocalCombat.roamingFleeKey] == 1)
            let slot = try #require(game.active?.moves.firstIndex { $0.power > 0 })
            game.performLocalCommand(.strike(slot: slot), seed: seed)
            #expect(game.battle != nil)
            #expect(game.battle?.opponentConditions?["escaped"] == nil)
            #expect(game.battle?.opponentConditions?[LocalCombat.roamingFleeKey] == nil)
            // Without the trap on the second turn it still fights: the run was the first turn's only.
            guard game.active?.hp ?? 0 > 0, game.battle?.awaitsPlayerSwitch == false, game.battle?.wild.hp ?? 0 > 0 else { continue }
            game.pokemon[lead].ability = nil
            game.performLocalCommand(.strike(slot: slot), seed: seed)
            // Ended only if the roamer fainted (and so left the roaming list), never because it ran.
            guard let battle = game.battle else {
                #expect(!game.roamingLegends.contains { $0.serverStats?.dexNumber == dex }); continue
            }
            #expect(battle.opponentConditions?["escaped"] == nil)
            #expect(game.roamingLegends.contains { $0.serverStats?.dexNumber == dex })
            checked = true
        }
        #expect(checked)
    }

    @Test func caughtIsGoneForGood() throws {
        let (met, dex) = try meetRoamer(try game(badges: 8))
        var game = met
        game.inventory.add(.masterBall)
        game.performLocalCommand(.startBattle, seed: 1)
        game.performLocalCommand(.capture(ball: .masterBall), seed: 1)
        #expect(game.battle == nil)
        #expect(game.pokemon.contains { $0.serverStats?.dexNumber == dex })
        #expect(!game.roamingLegends.contains { $0.serverStats?.dexNumber == dex })
        #expect(game.roamingLegendChance(of: dex) == 0)
        for seed in UInt64(0)..<3_000 { var copy = game; #expect(copy.drawRoamingLegend(seed: seed)?.serverStats?.dexNumber != dex) }
    }

    @Test func faintedComesBackHealedAtTheFirstChance() throws {
        let (met, dex) = try meetRoamer(try game(badges: 8))
        var fainted: TrainerGame?
        for seed in UInt64(0)..<40 {
            var game = met
            game.performLocalCommand(.startBattle, seed: seed)
            game.battle?.wild.hp = 1
            let slot = try #require(game.active?.moves.firstIndex { $0.power > 0 })
            game.performLocalCommand(.strike(slot: slot), seed: seed)
            if game.battle == nil, !game.roamingLegends.contains(where: { $0.serverStats?.dexNumber == dex }) { fainted = game; break }
        }
        let game = try #require(fainted)
        #expect(game.roamingLegendChance(of: dex) == TrainerGame.roamingChanceUnmet)
        #expect(!game.wildCaughtUniqueSpecies.contains(dex))
        let (again, _) = try meetRoamer(game, wanted: dex)
        let back = try #require(again.pendingEncounter?.pokemon)
        #expect(back.hp == back.maxHP && back.status == nil)
    }

    @Test func holdingOneFromATradeKeepsThatRoamerAway() throws {
        var game = try game(badges: 8)
        game.pokemon.append(GamePokemon(species: "Raikou", level: 40))
        #expect(game.roamingLegendChance(of: 243) == 0)
        #expect(game.roamingLegendChance(of: 244) == TrainerGame.roamingChanceUnmet)
    }

    /// User decision 2026-12-18: the Kanto legend ownership rule (party, every box, unsettled trade) covers the roamers.
    @Test func noRoamerWhileOneIsInABox() throws {
        var game = try game(badges: 8)
        game.storage.place(GamePokemon(species: "Entei", level: 40), box: 0, slot: 0, now: Date())
        #expect(game.roamingLegendChance(of: 244) == 0)
        for seed in UInt64(0)..<3_000 { var copy = game; #expect(copy.drawRoamingLegend(seed: seed)?.serverStats?.dexNumber != 244) }
        #expect(game.roamingLegendChance(of: 244, johto: false) == 0)
        #expect(!game.holdsUniqueSpecies(named: "Entei", johto: false))
        #expect(game.holdsUniqueSpecies(named: "Entei", johto: true))
    }

    @Test func aRoamerReceivedByTradeWhileWaitingKeepsTheBall() throws {
        let (met, dex) = try meetRoamer(try game(badges: 8))
        var game = met
        let name = try #require(game.pendingEncounter?.pokemon.name)
        game.performLocalCommand(.startBattle, seed: 1)
        game.pokemon.append(GamePokemon(species: name, level: 40))
        let balls = game.inventory.quantity(of: .pokeBall)
        game.performLocalCommand(.capture(ball: .pokeBall), seed: 1)
        #expect(game.inventory.quantity(of: .pokeBall) == balls)
        #expect(game.message == TradeRejection.alreadyOwned.message)
        #expect(game.battle != nil)
        #expect(!game.wildCaughtUniqueSpecies.contains(dex))
    }

    @Test func savesBeforeRoamersLoadAndRoamerStateRoundTrips() throws {
        let before = try game(badges: 8)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any])
        #expect(json["roamingLegends"] == nil)
        json.removeValue(forKey: "roamingLegends")
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.roamingLegends.isEmpty)
        #expect(!old.holdsJohtoData)

        var (met, _) = try meetRoamer(before)
        met.roamingLegends[0].hp = 7
        met.roamingLegends[0].status = .burn
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(met))
        #expect(loaded.roamingLegends == met.roamingLegends)
        #expect(loaded.holdsJohtoData)
    }
}

/// Fix round 1: flee and capture on every first-turn action, from a directly built roamer battle (no seed search).
struct JohtoRoamingFirstTurnTests {
    enum FirstAction: CaseIterable { case move, switchPokemon, item, failedBall }

    private func move(_ id: Int) throws -> GameMove { try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }

    /// A Lv.50 party whose lead knows only `leadMove`, facing a met Raikou that is waiting to run.
    private func roamerBattle(status: BattleStatus? = nil, leadMove: Int = 45) throws -> TrainerGame {
        var game = try JohtoEncounterFingerprint.readyGame(levels: [50, 50, 50])
        var random = LocalBattleRandom(state: 1)
        for index in game.pokemon.indices {
            game.pokemon[index].refreshLocalStats(random: &random)
            game.pokemon[index].ability = nil
            game.pokemon[index].hp = game.pokemon[index].maxHP
        }
        game.pokemon[0].moves = [try move(leadMove)]
        var roamer = GamePokemon(species: "Raikou", level: 50)
        roamer.refreshLocalStats(random: &random)
        roamer.ability = nil
        roamer.status = status
        game.roamingLegends = [roamer]
        game.pendingEncounter = WildEncounter(pokemon: roamer, createdAt: Date())
        game.performLocalCommand(.startBattle, seed: 1)
        #expect(game.battle?.opponentConditions?[LocalCombat.roamingFleeKey] == 1)
        return game
    }

    private func expectFled(_ game: TrainerGame, status: BattleStatus? = nil) {
        #expect(game.battle == nil)
        #expect(game.message.contains("도망쳤다") || game.message.contains("fled"), "\(game.message)")
        #expect(game.roamingLegends.count == 1 && game.roamingLegends.first?.status == status)
        #expect(!game.pokemon.contains { $0.name == "Raikou" })
    }

    @Test(arguments: FirstAction.allCases) func runsOnTheFirstTurnWhateverThePlayerDoes(_ action: FirstAction) throws {
        var game = try roamerBattle()
        switch action {
        case .move:
            game.performLocalCommand(.strike(slot: 0), seed: 1)
        case .switchPokemon:
            game.performLocalCommand(.switchGym(to: game.pokemon[1].id), seed: 1)
        case .item:
            game.pokemon[0].hp -= 10
            game.performLocalCommand(.useItem(.potion, on: nil, moveSlot: nil), seed: 1)
            #expect(game.pokemon[0].hp == game.pokemon[0].maxHP)
        case .failedBall:
            let wild = try #require(game.battle?.wild)
            // Pick the battle stream so this throw misses (CapturePolicy is seeded from it and the attempt number).
            let state = try #require((UInt64(0)..<200).first { state in
                !CapturePolicy.resolve(currentHP: wild.hp, maxHP: wild.maxHP, baseCatchRate: wild.baseCatchRate, ball: .pokeBall,
                                       status: wild.status, seed: "\(state):1:\(InventoryItem.pokeBall.rawValue)").success
            })
            game.battle?.localRandomState = state
            let balls = game.inventory.quantity(of: .pokeBall)
            game.performLocalCommand(.capture(ball: .pokeBall), seed: 1)
            #expect(game.inventory.quantity(of: .pokeBall) == balls - 1)
        }
        expectFled(game)
    }

    @Test func aSleepingRoamerStillRuns() throws {
        var game = try roamerBattle(status: .sleep)
        game.performLocalCommand(.strike(slot: 0), seed: 1)
        expectFled(game, status: .sleep)
    }

    @Test func aBallCatchesItBeforeItRuns() throws {
        var game = try roamerBattle()
        game.inventory.add(.masterBall)
        game.performLocalCommand(.capture(ball: .masterBall), seed: 1)
        #expect(game.battle == nil)
        #expect(game.pokemon.contains { $0.name == "Raikou" })
        #expect(game.roamingLegends.isEmpty)
        #expect(game.wildCaughtUniqueSpecies.contains(243))
    }

    /// Review item 4: the lead faints from its own recoil on the roamer's first turn. HGSS still runs the wild side's
    /// action after a fainted battler, so the roamer runs and no replacement prompt is left for an ended battle.
    @Test func aLeadFaintingFromRecoilStillEndsTheBattleWithTheRun() throws {
        var game = try roamerBattle(leadMove: 38)
        game.pokemon[0].hp = 1
        let leadID = game.pokemon[0].id
        let friendshipBefore = game.pokemon[0].progression.currentFriendship
        game.performLocalCommand(.strike(slot: 0), seed: 1)
        #expect(game.battle == nil)
        #expect(game.message.contains("도망쳤다") || game.message.contains("fled"), "\(game.message)")
        #expect(game.pokemon.first { $0.id == leadID }?.hp == 0)
        #expect(try #require(game.pokemon.first { $0.id == leadID }).progression.currentFriendship < friendshipBefore)
        #expect(game.activeID != leadID)
        let saved = try #require(game.roamingLegends.first)
        #expect(saved.hp < saved.maxHP)
    }

    /// Behaviour today: when the recoil faint leaves no healthy Pokémon the run does not apply; it is a normal defeat
    /// (`resolveLocalDefeat`), and the roamer's HP from the turn is still saved.
    @Test func aLastHealthyLeadFaintingFromRecoilIsANormalDefeat() throws {
        var game = try roamerBattle(leadMove: 38)
        for index in game.pokemon.indices.dropFirst() { game.pokemon[index].hp = 0 }
        game.pokemon[0].hp = 1
        let friendshipBefore = game.pokemon[0].progression.currentFriendship
        game.performLocalCommand(.strike(slot: 0), seed: 1)
        #expect(game.battle == nil)
        #expect(try #require(game.pokemon.first).progression.currentFriendship < friendshipBefore)
        let saved = try #require(game.roamingLegends.first)
        #expect(saved.hp < saved.maxHP)
    }

    @Test func tradeInAllowsOneRoamerPerSpeciesOnlyWithJohtoOn() throws {
        var game = try JohtoEncounterFingerprint.readyGame(levels: [50, 50, 50])
        var random = LocalBattleRandom(state: 2)
        var entei = GamePokemon(species: "Entei", level: 50)
        entei.refreshLocalStats(random: &random)
        var second = GamePokemon(species: "Entei", level: 50)
        second.refreshLocalStats(random: &random)
        #expect(game.tradeRejection(receiving: entei, johto: true) == nil)
        #expect(game.tradeRejection(receiving: entei, johto: false) == nil)
        // The first one arrives (`trade` itself also needs a trainer card and peer; the ownership rule is the same call).
        game.pokemon[1] = try #require(PokemonLegality.verified(entei))
        #expect(game.tradeRejection(receiving: second, giving: game.pokemon[2].id, johto: true) == .alreadyOwned)
        // Johto off keeps today's rule: only the Kanto five are limited.
        #expect(game.tradeRejection(receiving: second, giving: game.pokemon[2].id, johto: false) == nil)
        // Swapping the held one away for another is still allowed, as for the Kanto five.
        let held = try #require(game.pokemon.first { $0.name == "Entei" }?.id)
        #expect(game.tradeRejection(receiving: second, giving: held, johto: true) == nil)
    }

    /// TrainerGame+Codec: a save without `wildCaughtUniqueSpecies` whose nickname offer is a just-caught roamer
    /// records it on load (switch on), and a save with the history keeps it as written.
    @Test func aSaveHoldingACaughtRoamerDecodesConsistently() throws {
        var game = try roamerBattle()
        game.inventory.add(.masterBall)
        game.performLocalCommand(.capture(ball: .masterBall), seed: 1)
        let caughtID = try #require(game.pokemon.first { $0.name == "Raikou" }?.id)
        #expect(game.nicknameOfferID == caughtID)

        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(loaded.wildCaughtUniqueSpecies == game.wildCaughtUniqueSpecies)
        #expect(loaded.roamingLegends.isEmpty && loaded.roamingLegendChance(of: 243, johto: true) == 0)

        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json.removeValue(forKey: "wildCaughtUniqueSpecies")
        let legacy = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(legacy.wildCaughtUniqueSpecies.contains(243) == JohtoRelease.isEnabled)
    }
}
