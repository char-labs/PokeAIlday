import Foundation
import Testing
@testable import PetDomain

struct SpecialTrainerTests {
    private func pet(_ name: String, level: Int = 50, moves: [Int]) throws -> GamePokemon {
        var pet = GamePokemon(species: name, level: level), random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        return pet
    }

    @Test func trickRoomReversesSpeedOnlyWithinPriorityAndExpiresOrToggles() throws {
        var fast = try pet("Electrode", moves: [150,98])
        let slow = try pet("Slowpoke", moves: [433,150])
        var battle = BattleState(wild: slow, log: "")
        battle.localRandomState = 9
        func turn(_ slot: Int) -> [Bool] {
            var actors: [Bool] = []
            LocalCombat.turn(player: &fast, battle: &battle, slot: slot) { if $0.move != nil { actors.append($0.playerActs) } }
            return actors
        }
        battle.wild.moves = [slow.moves[0]]
        #expect(turn(0) == [true,false])
        #expect(battle.playerConditions?["trick-room"] == 4)
        battle.wild.moves = [slow.moves[1]]
        #expect(turn(0) == [false,true])
        #expect(turn(1) == [true,false])
        #expect(turn(0) == [false,true])
        #expect(turn(0) == [false,true])
        #expect(battle.playerConditions?["trick-room"] == nil)
        #expect(turn(0) == [true,false])
        battle.wild.moves = [slow.moves[0]]
        _ = turn(0)
        _ = turn(0)
        #expect(battle.opponentConditions?["trick-room"] == nil)
    }

    @Test func lightBallAndVoltTackleDealExtraDamageWithRecoil() throws {
        let pikachu = try pet("Pikachu", moves: [344])
        let wall = try pet("Snorlax", level: 100, moves: [150])
        func damage(item: String?) -> (hit: Int, recoil: Int) {
            var attacker = pikachu, battle = BattleState(wild: wall, log: "")
            attacker.heldItem = item
            battle.localRandomState = 42
            LocalCombat.turn(player: &attacker, battle: &battle, slot: 0)
            return (wall.hp - battle.wild.hp, pikachu.hp - attacker.hp)
        }
        let normal = damage(item: nil), boosted = damage(item: "light-ball")
        #expect(boosted.hit > normal.hit && normal.hit > 0)
        #expect(boosted.recoil == max(1, boosted.hit / 3))
    }

    @Test func mountSilverHailPersistsAndSitrusBerryHealsOnlyOnce() throws {
        var bird = try pet("Pidgeot", moves: [150]), lapras = try pet("Lapras", moves: [150])
        bird.heldItem = "sitrus-berry"
        bird.hp = bird.maxHP / 2
        var battle = BattleState(wild: bird, log: "")
        battle.weather = .mountSilverHail
        battle.localRandomState = 19
        LocalCombat.turn(player: &lapras, battle: &battle, slot: 0)
        #expect(battle.wild.heldItem == nil && battle.wild.hp == bird.hp + bird.maxHP / 4 - bird.maxHP / 16)
        for _ in 0..<5 { LocalCombat.turn(player: &lapras, battle: &battle, slot: 0) }
        #expect(battle.weather == .mountSilverHail)
        #expect(battle.wild.hp == bird.hp + bird.maxHP / 4 - 6 * (bird.maxHP / 16))
        #expect(lapras.hp == lapras.maxHP)
    }

    /// `for: .red` records the Green win that reveals Red.
    private func game(badges: Int = 8, for trainer: SpecialTrainer = .green) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7)
        game.earnedGymBadges = GymBadge.allCases.prefix(badges).map { .init(badge: $0, earnedAt: .distantPast) }
        if trainer == .red { game.defeatedSpecialTrainers = [SpecialTrainer.green.rawValue] }
        return game
    }

    /// 2026-11-29 is a Sunday.
    private func sunday(_ hour: Int, day: Int = 29) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    /// Beats all six with a level 100 lead against opponents at 1 HP.
    private func win(_ trainer: SpecialTrainer, in game: inout TrainerGame, now: Date = .distantPast, seed: UInt64 = 1) throws {
        var lead = try pet("Mewtwo", level: 100, moves: [245])
        _ = lead.moves[0].applyPPUp()
        game.pokemon = [lead]
        game.activeID = lead.id
        game.performLocalCommand(.startTrainerBattle(trainer), now: now, seed: seed)
        var battle = try #require(game.battle)
        battle.wild.hp = 1
        for index in 0..<5 { battle.gym?.remainingOpponents[index].hp = 1 }
        game.battle = battle
        game.bossTrainerItems = nil // Red's Full Restores: TrainerItemPolicyTests.
        for _ in 0..<6 { game.performLocalCommand(.strike(slot: 0), now: now) }
        #expect(game.battle == nil)
    }

    /// Green follows the leaders: Sunday 18:00-23:59 (pmtel_book PHONE_CONTACT_BLUE), one win a week, no money lost.
    @Test func greenComesBackOnSundayEveningsWithTheOriginalRematchParty() throws {
        var game = game()
        try win(.green, in: &game)
        #expect(!game.canBattle(.green, at: sunday(17)) && game.canBattle(.green, at: sunday(18)))
        #expect(!game.canBattle(.green, at: sunday(20, day: 28)))
        let money = game.money
        var opening: [String] = []
        game.performLocalCommand(.startTrainerBattle(.green), now: sunday(20), seed: 1) { opening.append($0.message) }
        let battle = try #require(game.battle), gym = try #require(battle.gym)
        let party = [battle.wild] + gym.remainingOpponents
        #expect(opening.first == SpecialTrainer.green.openingPages(rematch: true).first)
        #expect(party.map(\.name) == ["Exeggutor", "Machamp", "Rhydon", "Arcanine", "Tyranitar", "Pidgeot"])
        #expect(party.map { $0.progression.profile.level } == [67, 69, 70, 68, 70, 72])
        #expect(party.allSatisfy { $0.moves.count == 4 && $0.moves.allSatisfy { $0.supported == true && LocalCombat.executable($0) } })
        #expect(party.last?.progression.profile.level == SpecialTrainer.green.rematchAce.level)
        #expect(gym.isRematch && LocalGameSaveStore.isLegal(game))
        // A loss costs nothing and leaves the evening open; a win closes it until next Sunday.
        game.performLocalCommand(.forfeitGym, now: sunday(20))
        #expect(game.battle == nil && game.money == money && game.canBattle(.green, at: sunday(20)))
        try win(.green, in: &game, now: sunday(20))
        #expect(!game.canBattle(.green, at: sunday(21)) && game.canBattle(.green, at: sunday(18, day: 36)))
        #expect(game.defeatedSpecialTrainers == ["green"])
    }

    /// HGSS: `FLAG_UNK_25F` hides Red after a win (D41R0108); entering the Hall of Fame clears it (T10R0701).
    @Test func redComesBackOnlyAfterTheLeagueIsCleared() throws {
        var game = game(for: .red)
        try win(.red, in: &game)
        #expect(!game.canBattle(.red, at: sunday(20)))
        game.redReturned = true
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(game.canBattle(.red, at: sunday(20)))
        game.performLocalCommand(.startTrainerBattle(.red), now: sunday(20), seed: 1)
        game.performLocalCommand(.forfeitGym, now: sunday(20))
        #expect(game.canBattle(.red, at: sunday(20))) // Losing keeps him on the summit.
        try win(.red, in: &game, now: sunday(20))
        #expect(!game.canBattle(.red, at: sunday(20)))
    }

    @Test func greenAndRedStayHiddenUntilRevealedInOrder() throws {
        let seven = game(badges: 7)
        #expect(seven.revealedSpecialTrainers.isEmpty && seven.nextSpecialTrainer == nil && !seven.hasNewSpecialTrainer)
        var online = game()
        online.serverAuthority = true
        #expect(online.revealedSpecialTrainers.isEmpty)

        var game = game()
        #expect(game.revealedSpecialTrainers == [.green] && game.nextSpecialTrainer == .green && game.hasNewSpecialTrainer)
        game.performLocalCommand(.startTrainerBattle(.red), seed: 1)
        #expect(game.battle == nil && game.metSpecialTrainers.isEmpty)
        game.performLocalCommand(.startTrainerBattle(.green), seed: 1)
        #expect(game.metSpecialTrainers == ["green"] && !game.hasNewSpecialTrainer)
        game.performLocalCommand(.forfeitGym)
        #expect(game.defeatedSpecialTrainers.isEmpty && game.nextSpecialTrainer == .green)

        try win(.green, in: &game)
        #expect(game.message.contains(L10n.t("그보다 더 강한 누군가가 기다리고 있다는 이야기가 들린다…")))
        #expect(game.revealedSpecialTrainers == [.green, .red] && game.nextSpecialTrainer == .red && game.hasNewSpecialTrainer)
        // Outside Green's Sunday evening there is no rematch.
        game.performLocalCommand(.startTrainerBattle(.green), now: sunday(12), seed: 2)
        #expect(game.battle == nil && game.defeatedSpecialTrainers == ["green"])

        try win(.red, in: &game)
        #expect(game.nextSpecialTrainer == nil && game.hasDefeated(.red) && !game.hasNewSpecialTrainer)
        for trainer in SpecialTrainer.allCases {
            game.performLocalCommand(.startTrainerBattle(trainer), now: sunday(12), seed: 3)
            #expect(game.battle == nil)
        }
        let resumed = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(resumed.metSpecialTrainers == ["green", "red"] && resumed.defeatedSpecialTrainers == ["green", "red"])
        let legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TrainerGame())) as? [String: Any]
        #expect(legacy?["metSpecialTrainers"] == nil && legacy?["defeatedSpecialTrainers"] == nil)
    }

    @Test func partySizeMatchesTheHiddenParties() {
        for trainer in SpecialTrainer.allCases {
            var random = LocalBattleRandom(state: 1)
            #expect(trainer.party(random: &random).count == trainer.partySize)
        }
    }

    @Test func aceIsTheHighestLevelMemberOfTheParty() {
        for trainer in SpecialTrainer.allCases {
            var random = LocalBattleRandom(state: 1)
            let party = trainer.party(random: &random).map(\.progression.profile)
            let top = party.map(\.level).max()
            let ace = party.last { $0.level == top }
            #expect(ace?.speciesName == trainer.ace.species && ace?.level == trainer.ace.level)
        }
    }

    @Test func eightBadgesUnlockBothOriginalTeamsIndependently() throws {
        for trainer in SpecialTrainer.allCases {
            var locked = game(badges: 7, for: trainer)
            locked.performLocalCommand(.startTrainerBattle(trainer), seed: 1)
            #expect(locked.battle == nil)
            var game = game(for: trainer)
            var opening: [LocalBattleStep] = []
            game.performLocalCommand(.startTrainerBattle(trainer), seed: 1) { opening.append($0) }
            let starts = opening.filter { $0.weather?.phase == .overworldStart }
            #expect(starts.count == (trainer == .red ? 1 : 0))
            if trainer == .red { #expect(starts.first?.startsBattle == true) }
            let battle = try #require(game.battle)
            let challenge = try #require(battle.gym)
            let party = [battle.wild] + challenge.remainingOpponents
            let green = trainer == .green
            #expect(challenge.gymId == trainer.rawValue && challenge.badge == nil && challenge.opponentCount == 6)
            #expect(party.map(\.name) == (green ? ["Exeggutor","Arcanine","Rhydon","Gyarados","Machamp","Pidgeot"] : ["Pikachu","Lapras","Snorlax","Venusaur","Charizard","Blastoise"]))
            #expect(party.map { $0.progression.profile.level } == (green ? [55,58,58,52,56,60] : [88,80,82,84,84,84]))
            let ids = green ? [[437,94,95,433],[46,406,394,245],[224,444,422,89],[423,127,349,216],[223,89,444,9],[216,18,403,119]]
                            : [[344,231,98,85],[59,362,94,34],[247,242,59,416],[188,202,79,338],[394,403,307,406],[411,308,59,430]]
            #expect(party.map { $0.moves.compactMap(\.moveId) } == ids)
            #expect(party.allSatisfy { $0.moves.allSatisfy { $0.pp == $0.maxPP && $0.supported == true && LocalCombat.executable($0) } })
            #expect(party.compactMap(\.heldItem) == [green ? "sitrus-berry" : "light-ball"])
            #expect(battle.opponentPolicy == "local-adaptive-v1")
            #expect(battle.weather == (green ? nil : .mountSilverHail))
            #expect(LocalGameSaveStore.isLegal(game))
            var resumed = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
            #expect(resumed.battle == battle)
            resumed.performLocalCommand(.startTrainerBattle(green ? .red : .green))
            #expect(resumed.battle == battle)
            resumed.performLocalCommand(.forfeitGym)
            #expect(resumed.battle == nil && resumed.earnedGymBadges == game.earnedGymBadges)
        }
    }

    @Test func greenCommentsOnceAtHalfHPEvenAfterHealingAndReloading() throws {
        var game = game()
        game.performLocalCommand(.startTrainerBattle(.green), seed: 1)
        game.battle?.gym?.remainingOpponents.removeAll()
        func comments(_ game: inout TrainerGame) -> [String] {
            var lines: [String] = []
            game.finishLocalTurn(now: .distantPast) { if $0.trainerAppearance == .entering { lines.append($0.message) } }
            return lines
        }
        let half = try #require(game.battle?.wild.maxHP) / 2
        #expect(comments(&game) == ["후후후... 이렇게\n방심하게 한 후... 쓰러뜨린다!"])
        game.battle?.wild.hp = half + 1
        #expect(comments(&game).isEmpty)
        game.battle?.wild.hp = half
        #expect(comments(&game) == ["방심한 것은 나인가?"])
        var restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        restored.battle?.wild.hp = half + 4
        #expect(comments(&restored).isEmpty)
        restored.battle?.wild.hp = 1
        #expect(comments(&restored).isEmpty)
    }

    @Test func redOnlySpeaksAfterWinningWhenThePartyBlacksOut() throws {
        for trainer in SpecialTrainer.allCases {
            var game = game(for: trainer)
            game.performLocalCommand(.startTrainerBattle(trainer), seed: 3)
            game.pokemon[0].hp = 0
            var steps: [LocalBattleStep] = []
            game.finishLocalTurn(now: .distantPast) { steps.append($0) }
            #expect(steps.filter { $0.trainerAppearance == .wonBattle }.map(\.message) ==
                    (trainer == .red ? ["...... ...... ......"] : []))
            #expect(game.battle == nil && !game.hasDefeated(trainer))
        }
    }

    /// BattleLose never slides the winner out: Red stays on screen through the payout and the blackout.
    @Test func redStaysOnScreenFromHisWinUntilTheBlackoutEnds() throws {
        var game = game(for: .red)
        game.performLocalCommand(.startTrainerBattle(.red), seed: 3)
        game.pokemon[0].hp = 0
        var steps: [LocalBattleStep] = []
        game.finishLocalTurn(now: .distantPast) { steps.append($0) }
        let entry = try #require(steps.firstIndex { $0.trainerAppearance == .wonBattle })
        let rescue = try #require(steps.firstIndex { $0.defeatStage == .rescue })
        let after = steps[(entry + 1)..<rescue]
        #expect(after.count >= 5)
        #expect(after.allSatisfy { $0.trainerAppearance != nil && $0.trainerAppearance?.slidesIn == false })
    }

    @Test func allSixOpponentsResolveWithoutIssuingGymRewards() throws {
        for trainer in SpecialTrainer.allCases {
            var game = game(for: trainer)
            var lead = try pet("Mewtwo", level: 100, moves: [245])
            _ = lead.moves[0].applyPPUp()
            game.pokemon = [lead]
            game.activeID = lead.id
            game.performLocalCommand(.startTrainerBattle(trainer), seed: 1)
            var battle = try #require(game.battle)
            battle.wild.hp = 1
            for index in 0..<5 { battle.gym?.remainingOpponents[index].hp = 1 }
            game.battle = battle
            game.bossTrainerItems = nil // Red's Full Restores: TrainerItemPolicyTests.
            let inventory = game.inventory, badges = game.earnedGymBadges, money = game.money
            var defeated = Set<UUID>()
            for _ in 0..<6 {
                let opponent = try #require(game.battle?.wild)
                defeated.insert(opponent.id)
                var entries = [LocalBattleStep]()
                game.performLocalCommand(.strike(slot: 0)) { entries.append($0) }
                let lines = entries.filter { $0.trainerAppearance == .entering }.map(\.message)
                if game.battle == nil {
                    #expect(lines == [trainer.defeatLine])
                    let win = try #require(entries.firstIndex { $0.message.contains("에게 승리했다!") })
                    #expect(entries[win + 1].message == trainer.defeatLine)
                    #expect(entries.filter { $0.trainerAppearance == .fieldDialogue }.map(\.message) == trainer.afterBattlePages(rematch: false))
                    if trainer == .green { #expect(entries.last?.message.contains("기다리고 있다는 이야기") == true) }
                } else if trainer == .green && defeated.count == 5 {
                    #expect(lines == ["후후후... 이렇게\n방심하게 한 후... 쓰러뜨린다!"])
                } else {
                    #expect(lines.isEmpty)
                }
            }
            #expect(defeated.count == 6 && game.battle == nil)
            #expect(game.message.contains(trainer.name))
            #expect(game.inventory == inventory && game.earnedGymBadges == badges && game.money == money)
            game.performLocalCommand(.startTrainerBattle(trainer), seed: 2)
            #expect(game.battle == nil)
        }
    }
}
