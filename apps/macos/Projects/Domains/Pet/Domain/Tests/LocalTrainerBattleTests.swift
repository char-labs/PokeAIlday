import Foundation
import Testing
@testable import PetDomain

/// Spec 2026-12-04-local-trainer-battles. Original sources: `sPrizeMoneyTbl`/`CalcPrizeMoney`, `trainers.json`
/// TRMSG_LOSE and msg_0197_00793 at pret/pokeheartgold e1d5a46.
struct LocalTrainerBattleTests {
    private func game(levels: [Int]) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7)
        var random = LocalBattleRandom(state: 3)
        game.pokemon = levels.map { level in
            var pet = GamePokemon(species: "Wartortle", level: level)
            pet.refreshLocalStats(random: &random)
            pet.moves = GymLeaderParty.levelUpMoves(for: pet)
            return pet
        }
        game.activeID = game.pokemon[0].id
        return game
    }

    /// The fourth gauge encounter, after three wild ones that were run from.
    private func trainerEncounter(in game: inout TrainerGame, seed: UInt64 = 11) throws -> WildEncounter {
        var now = Date(timeIntervalSince1970: 1_000_000)
        for index in 0..<4 {
            game.encounterXP = TrainerGame.localEncounterCredits
            let created = game.createLocalEncounter(now: now, seed: seed + UInt64(index))
            #expect(created)
            let encounter = try #require(game.pendingEncounter)
            #expect((encounter.trainer != nil) == (index == 3))
            if index < 3 { game.performLocalCommand(.runAway, now: now); now += 200 }
        }
        return try #require(game.pendingEncounter)
    }

    @Test func classesUseTheOriginalPrizeFactorsLoseLinesAndKantoParties() {
        let kanto = LocalTrainerClass.available(johto: false)
        let factors = Dictionary(uniqueKeysWithValues: kanto.map { ($0.id, $0.prizeFactor) })
        #expect(factors == ["youngster": 4, "lass": 4, "camper": 4, "picnicker": 4, "bug-catcher": 4, "hiker": 8,
                            "fisherman": 8, "black-belt": 6, "psychic": 8, "firebreather": 8, "biker": 4, "bird-keeper": 8,
                            "ace-trainer-m": 15, "ace-trainer-f": 15])
        let legendary: Set = [144, 145, 146, 150, 151]
        #expect(kanto.allSatisfy { trainer in
            let parties = trainer.parties(johto: false)
            return !parties.isEmpty && parties.allSatisfy { $0.allSatisfy { (1...151).contains($0) && !legendary.contains($0) } }
        })
        // Lasses before stage 5: 16 species (spec 2026-12-17-johto-generation, "원작에서 확인한 사실").
        #expect(Set(kanto.first { $0.id == "lass" }!.parties(johto: false).joined()).count == 16)
        for trainer in kanto {
            #expect(L10n.with(.english) { trainer.losePagesText } == trainer.losePages)
            #expect(L10n.with(.english) { trainer.name } != trainer.name)
        }
        // CalcPrizeMoney doubled (app choice): Lv.20 Youngster ¥640 and Bird Keeper ¥1,280, against ¥400 for a Lv.20 wild Pokémon.
        #expect(LocalTrainerClass.with(gymID: "trainer-youngster")?.prize(lastLevel: 20) == 640)
        #expect(LocalTrainerClass.with(gymID: "trainer-bird-keeper")?.prize(lastLevel: 20) == 1_280)
    }

    /// Johto stage 5 Task 1 (docs/plans/2026-12-18-johto-stage5-opponents.md): parties re-exported over #1-251 without
    /// legendaries, and five classes with a prize factor of 8 or less from `sPrizeMoneyTbl`.
    @Test func johtoAddsSecondGenerationPartiesAndFiveClasses() {
        let johto = LocalTrainerClass.available(johto: true)
        let added = Dictionary(uniqueKeysWithValues: johto.filter(\.johto).map { ($0.id, [$0.trainerClass, $0.prizeFactor]) })
        #expect(added == ["swimmer-m": [42, 4], "swimmer-f": [43, 4], "juggler": [31, 8], "scientist": [113, 8], "boarder": [115, 8]])
        #expect(johto.count == 19 && LocalTrainerClass.all.count == 19)
        let legendary: Set = [144, 145, 146, 150, 151, 243, 244, 245, 249, 250, 251]
        #expect(johto.allSatisfy { trainer in
            let parties = trainer.parties(johto: true)
            return !parties.isEmpty && parties.allSatisfy { $0.allSatisfy { (1...251).contains($0) && !legendary.contains($0) } }
        })
        // Lasses: 16 → 25 species. Thirteen of the fourteen Kanto classes gain a second-generation Pokémon.
        #expect(Set(johto.first { $0.id == "lass" }!.parties(johto: true).joined()).count == 25)
        #expect(johto.filter { !$0.johto && $0.parties(johto: true).joined().contains { $0 > 151 } }.count == 13)
        for trainer in johto where trainer.johto {
            #expect(L10n.with(.english) { trainer.losePagesText } == trainer.losePages)
            #expect(L10n.with(.english) { trainer.name } != trainer.name)
        }
    }

    @Test func johtoLeadsBackThroughFriendshipAndHeldItemEvolutions() {
        // Below their lowest trainer level (Steelix 40, Crobat 42, Pikachu 16) they go back to Onix (11), Golbat (22)
        // and Pichu (13) through the Metal Coat trade and friendship, only with Johto on.
        #expect(LocalTrainerClass.stage(of: 208, at: 20, johto: true) == 95)
        #expect(LocalTrainerClass.stage(of: 169, at: 30, johto: true) == 42)
        #expect(LocalTrainerClass.stage(of: 25, at: 14, johto: true) == 172)
        // Off, a low Pikachu has no earlier stage, as before stage 5.
        #expect(LocalTrainerClass.stage(of: 25, at: 14, johto: false) == nil)
    }

    @Test func speciesFollowTheLevelBackwardAndThroughLevelEvolutions() {
        #expect(LocalTrainerClass.stage(of: 76, at: 10) == 74)   // Golem → Graveler → Geodude
        #expect(LocalTrainerClass.stage(of: 19, at: 40) == 20)   // Rattata → Raticate (Lv.20)
        #expect(LocalTrainerClass.stage(of: 16, at: 40) == 18)   // Pidgey → Pidgeotto → Pidgeot (Lv.36)
        #expect(LocalTrainerClass.stage(of: 45, at: 60) == 45)   // Vileplume stays: no level evolution
        #expect(LocalTrainerClass.stage(of: 75, at: 60) == 75)   // Graveler: trade evolutions are not followed
    }

    @Test(arguments: LocalTrainerClass.all.map(\.id))
    func partiesFitThePlayersPartySizeAndLevel(id: String) throws {
        let trainer = try #require(LocalTrainerClass.all.first { $0.id == id })
        for levels in [[5], [30, 30], [30, 31, 29, 30, 30, 30]] {
            let game = game(levels: levels)
            let center = game.localLevelCenter
            for seed in UInt64(0)..<30 {
                var random = LocalBattleRandom(state: seed)
                let party = game.localTrainerParty(trainer, johto: true, random: &random)
                // At Lv.5 a class whose original Pokémon all start higher has nobody to send (it is skipped).
                #expect(levels == [5] || !party.isEmpty)
                #expect(party.count <= min(LocalTrainerClass.maximumPartySize, levels.count))
                for pet in party {
                    let level = pet.progression.profile.level
                    let dex = try #require(KantoSpecies.species(named: pet.name)?.dexNumber)
                    #expect((max(2, center - 4)...max(2, center)).contains(level))
                    #expect(level >= LocalTrainerClass.minimumLevel(dex, johto: true))
                    // Like the original, a low-level Magikarp or Abra may know only Splash or Teleport.
                    #expect(!pet.moves.isEmpty)
                    #expect(LocalGameSaveStore.isLegal(pet))
                }
            }
        }
    }

    /// User request 2026-12-04: at most five, and four or five only rarely (app choice: 10 % and 5 %).
    @Test func fourOrFivePokemonAreRare() throws {
        let full = game(levels: [30, 30, 30, 30, 30, 30])
        func sizes(_ id: String) throws -> [Int: Int] {
            let trainer = try #require(LocalTrainerClass.all.first { $0.id == id })
            var counts: [Int: Int] = [:]
            for seed in UInt64(0)..<2000 {
                var random = LocalBattleRandom(state: seed)
                counts[full.localTrainerParty(trainer, random: &random).count, default: 0] += 1
            }
            return counts
        }
        // Fishermen have original parties of four, five and six.
        let fisherman = try sizes("fisherman")
        #expect(fisherman[6] == nil)
        #expect((150...250).contains(fisherman[4] ?? 0) && (60...140).contains(fisherman[5] ?? 0))
        // Lasses never have more than three in the original; a four- or five-roll stays at three.
        #expect(try sizes("lass").keys.allSatisfy { $0 <= 3 })
        // Two in the player's party: never more than two.
        let pair = game(levels: [30, 30])
        let fisher = try #require(LocalTrainerClass.all.first { $0.id == "fisherman" })
        for seed in UInt64(0)..<200 {
            var random = LocalBattleRandom(state: seed)
            #expect(pair.localTrainerParty(fisher, random: &random).count <= 2)
        }
    }

    @Test func aStarterLevelPartyStillMeetsTheEarlyClasses() {
        let game = game(levels: [5])
        let fielded = LocalTrainerClass.all.filter { trainer in
            var random = LocalBattleRandom(state: 1)
            return !game.localTrainerParty(trainer, random: &random).isEmpty
        }.map(\.id)
        #expect(fielded.contains("youngster") && fielded.contains("bug-catcher"))
    }

    @Test func everyFourthEncounterIsATrainerWhoWaitsAndCannotBeRunFrom() throws {
        var game = game(levels: [20, 20])
        let encounter = try trainerEncounter(in: &game)
        let pending = try #require(encounter.trainer)
        let trainer = try #require(pending.trainerClass)
        #expect(game.localWildEncountersSinceTrainer == 0)
        #expect(LocalGameSaveStore.isLegal(game))

        game.performLocalCommand(.runAway)
        #expect(game.pendingEncounter == encounter && game.message == TrainerGame.noRunningFromTrainerMessage)

        let resumed = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(resumed.pendingEncounter == encounter)
        let legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TrainerGame())) as? [String: Any]
        #expect(legacy?["localWildEncountersSinceTrainer"] == nil)

        game.performLocalCommand(.startBattle, seed: 5)
        let battle = try #require(game.battle)
        let challenge = try #require(battle.gym)
        #expect(game.pendingEncounter == nil)
        #expect(challenge.gymId == trainer.gymID && challenge.rulesVersion == LocalTrainerClass.rulesVersion && challenge.badge == nil)
        #expect([battle.wild] + challenge.remainingOpponents == [encounter.pokemon] + pending.remainingOpponents)
        #expect(challenge.opponentCount == 1 + pending.remainingOpponents.count)
    }

    @Test func trainersBlockRunningAndBallsAndPayThePrizeWithoutHealing() throws {
        var game = game(levels: [20, 20])
        let pending = try #require(try trainerEncounter(in: &game).trainer)
        let trainer = try #require(pending.trainerClass)
        var lead = GamePokemon(species: "Mewtwo", level: 99), random = LocalBattleRandom(state: 1)
        lead.refreshLocalStats(random: &random)
        lead.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 245 })]
        _ = lead.moves[0].applyPPUp()
        game.pokemon[0] = lead
        game.activeID = lead.id
        game.pokemon[1].hp = 1
        game.performLocalCommand(.startBattle, seed: 5)
        // The class drawn depends on the class list; plain damaging moves keep every class's turns comparable (no Sing).
        var started = try #require(game.battle)
        started.wild.moves = started.wild.moves.filter { $0.power > 0 }
        for index in started.gym!.remainingOpponents.indices {
            started.gym!.remainingOpponents[index].moves = started.gym!.remainingOpponents[index].moves.filter { $0.power > 0 }
        }
        game.battle = started

        let before = try #require(game.battle)
        game.performLocalCommand(.runAway)
        #expect(game.battle == before && game.message == TrainerGame.noRunningFromTrainerMessage)

        let balls = game.inventory.quantity(of: .pokeBall)
        var pages: [String] = []
        game.performLocalCommand(.capture(ball: .pokeBall)) { pages.append($0.message) }
        #expect(game.inventory.quantity(of: .pokeBall) == balls)
        #expect(pages.contains(L10n.t("트레이너가 볼을 튕겨내 버렸다!")))

        var battle = try #require(game.battle)
        battle.wild.hp = 1
        for index in battle.gym!.remainingOpponents.indices { battle.gym?.remainingOpponents[index].hp = 1 }
        let last = battle.gym?.remainingOpponents.last ?? battle.wild
        game.battle = battle
        let money = game.money
        var steps: [LocalBattleStep] = []
        for _ in 0...battle.gym!.remainingOpponents.count {
            game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        }
        #expect(game.battle == nil)
        // Gauge trainers give the wild 1.25×, not HGSS's trainer 1.5× (user decision 2026-12-04).
        let first = try #require(steps.compactMap(\.experienceAward).first)
        let dex = try #require(before.wild.serverStats?.dexNumber ?? KantoSpecies.species(named: before.wild.name)?.dexNumber)
        #expect(first.rawExperience == BattleExperiencePolicy.share(defeatedDex: dex, level: before.wild.progression.profile.level,
                                                                     isTrainer: false, participants: 1))
        #expect(first.rawExperience != BattleExperiencePolicy.share(defeatedDex: dex, level: before.wild.progression.profile.level,
                                                                     isTrainer: true, participants: 1))
        #expect(game.money == money + trainer.prize(lastLevel: last.progression.profile.level))
        #expect(game.pokemon[1].hp == 1)
        let entering = steps.first { $0.trainerAppearance == .entering }
        #expect(entering?.message == trainer.losePagesText.first && entering?.gymID == trainer.gymID)
        #expect(steps.last?.message == L10n.t("상금으로 {prize}원을 손에 넣었다!", ["prize": "\(trainer.prize(lastLevel: last.progression.profile.level))"]))
    }

    @Test func losingToATrainerCostsMoneyAndHealsLikeAGymBattle() throws {
        var game = game(levels: [20, 20])
        _ = try trainerEncounter(in: &game)
        game.performLocalCommand(.startBattle, seed: 5)
        let loss = try #require(game.localForfeitMoneyLoss)
        #expect(loss > 0)
        let money = game.money
        for index in game.pokemon.indices { game.pokemon[index].hp = 0 }
        var lines: [String] = []
        game.finishLocalTurn(now: .distantPast) { lines.append($0.message) }
        #expect(game.battle == nil && game.money == money - loss)
        // msg_0197_00036 → 00035 (a trainer battle pays out; a wild one drops money in panic) → 00037.
        let paid = L10n.t("상금으로 {loss}원을 건네주었다!", ["loss": "\(loss)"])
        let order = [L10n.t("더 이상 싸울 수 있는 포켓몬이 없다!"), paid, L10n.t("눈앞이 깜깜해졌다!")].map { lines.firstIndex(of: $0) }
        #expect(order.allSatisfy { $0 != nil } && order == order.sorted { ($0 ?? 0) < ($1 ?? 0) }, "\(lines)")
        #expect(game.pokemon.allSatisfy { $0.hp == $0.maxHP })
    }
}
