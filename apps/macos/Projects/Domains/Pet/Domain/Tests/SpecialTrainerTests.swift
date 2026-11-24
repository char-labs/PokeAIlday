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

    private func game(badges: Int = 8) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7)
        game.earnedGymBadges = GymBadge.allCases.prefix(badges).map { .init(badge: $0, earnedAt: .distantPast) }
        return game
    }

    @Test func eightBadgesUnlockBothOriginalTeamsIndependently() throws {
        for trainer in SpecialTrainer.allCases {
            var locked = game(badges: 7)
            locked.performLocalCommand(.startTrainerBattle(trainer), seed: 1)
            #expect(locked.battle == nil)
            var game = game()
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

    @Test func allSixOpponentsResolveWithoutIssuingGymRewards() throws {
        for trainer in SpecialTrainer.allCases {
            var game = game()
            var lead = try pet("Mewtwo", level: 100, moves: [245])
            _ = lead.moves[0].applyPPUp()
            game.pokemon = [lead]
            game.activeID = lead.id
            game.performLocalCommand(.startTrainerBattle(trainer), seed: 1)
            var battle = try #require(game.battle)
            battle.wild.hp = 1
            for index in 0..<5 { battle.gym?.remainingOpponents[index].hp = 1 }
            game.battle = battle
            let inventory = game.inventory, badges = game.earnedGymBadges, money = game.money
            var defeated = Set<UUID>()
            for _ in 0..<6 {
                let opponent = try #require(game.battle?.wild)
                defeated.insert(opponent.id)
                game.performLocalCommand(.strike(slot: 0))
            }
            #expect(defeated.count == 6 && game.battle == nil)
            #expect(game.message.contains(trainer.name))
            #expect(game.inventory == inventory && game.earnedGymBadges == badges && game.money == money)
            game.performLocalCommand(.startTrainerBattle(trainer), seed: 2)
            #expect(game.battle?.gym?.remainingCount == 6)
        }
    }
}
