import Foundation
import Testing
@testable import PetDomain

struct LocalDefeatTests {
    private func pet(_ name: String, level: Int = 30, move: Int = 150, hp: Int? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: name, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random); pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        if let hp { pet.hp = hp }
        return pet
    }
    private func game(_ party: [GamePokemon], gym: Bool = false, money: Int = 5000, opponent: GamePokemon? = nil, own: [String: Int] = [:]) throws -> TrainerGame {
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var battle = BattleState(wild: try opponent ?? pet("Mewtwo", level: 100, move: 129), log: "")
        battle.localRandomState = 1
        battle.playerStages = ["speed": -6]; battle.opponentStages = ["speed": 6]
        battle.playerConditions = own
        if gym { battle.gym = .init(gymId: "boulder", remainingOpponents: [try pet("Geodude")], opponentCount: 2) }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString; json["money"] = money
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
    /// HGSS CalcMoneyLoss: highest party level × 4 × sBadgePenalty[min(badges, 8)], capped at the wallet
    /// (2026-12-20 user decision: back from the app's doubled loss to the original).
    @Test func moneyLossMatchesEveryBadgeFactorAndCapsWallet() {
        for (badges, factor) in [2,4,6,9,12,16,20,25,30].enumerated() {
            #expect(LocalDefeatPolicy.moneyLoss(highestLevel: 42, badges: badges, money: 999999) == 42 * 4 * factor)
        }
        #expect(LocalDefeatPolicy.moneyLoss(highestLevel: 42, badges: 16, money: 999999) == 42 * 120)
        #expect(LocalDefeatPolicy.moneyLoss(highestLevel: 100, badges: 8, money: 19) == 19)
        #expect(LocalDefeatPolicy.moneyLoss(highestLevel: 100, badges: 8, money: 0) == 0)
    }
    @Test func wildAndGymDefeatUseOrderedPagesThenRestoreEveryMemberExactlyOnce() throws {
        var active = try pet("Bulbasaur", hp: 1)
        var bench = try pet("Squirtle", level: 50, hp: 0)
        active.moves[0].pp = 4; bench.moves[0].pp = 0; bench.status = .poison
        for gym in [false, true] {
            var trainer = try game([active, bench], gym: gym)
            let inventory = trainer.inventory
            var pages: [LocalBattleStep] = []
            trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
            #expect(trainer.battle == nil && trainer.pendingEncounter == nil)
            #expect(trainer.money == 4600) // Lv.50 × 4 × 2 (CalcMoneyLoss)
            #expect(trainer.inventory == inventory && trainer.earnedGymBadges.isEmpty)
            #expect(trainer.pokemon.allSatisfy { $0.hp == $0.maxHP && $0.status == nil && $0.battleSubstitute != true && $0.moves.allSatisfy { $0.pp == $0.maxPP } })
            // The fainted lead loses 5 friendship to a foe 30+ levels higher (FAINT_LARGE); the rest of its growth is unchanged.
            var fainted = active.progression
            fainted.friendship = fainted.friendship.map { $0 - 5 }
            #expect(trainer.pokemon.map(\.progression) == [fainted, bench.progression])
            #expect(!pages.contains { $0.experienceAward != nil })
            #expect(pages.filter { $0.faintedSideIsPlayer == true }.count == 1)
            #expect(pages.compactMap(\.defeatStage) == [.sceneFade, .blackout, .exitFade, .rescue, .rescueExit, .recovered])
            #expect(pages.first { $0.defeatStage == .blackout }?.player.hp == 0)
            #expect(pages.last?.player.hp == trainer.active?.maxHP)
            #expect(pages.contains { $0.message.contains(gym ? "건네주었다" : "떨어뜨렸다") })
            let saved = trainer
            trainer.performLocalCommand(.strike(slot: 0))
            #expect(trainer == saved)
            #expect(try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(trainer)) == saved)
        }
    }
    @Test func healthyReserveWaitsForSelectionWithoutChargingOrHealing() throws {
        let active = try pet("Bulbasaur", hp: 1), reserve = try pet("Squirtle")
        var trainer = try game([active, reserve])
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(trainer.battle?.awaitsPlayerSwitch == true && trainer.activeID == active.id && trainer.money == 5000)
        #expect(trainer.pokemon[0].hp == 0 && trainer.pokemon[1].hp == reserve.hp)
        #expect(pages.allSatisfy { $0.defeatStage == nil })
        #expect(pages.compactMap(\.pokemonTransition).isEmpty)
        trainer.performLocalCommand(.switchGym(to: reserve.id)) { pages.append($0) }
        #expect(trainer.activeID == reserve.id && trainer.battle?.awaitsPlayerSwitch == false)
        #expect(pages.compactMap(\.pokemonTransition).map(\.kind) == [.sendOut])
        #expect(trainer.battle?.wild.moves.first?.pp == 19)
    }
    @Test func zeroMoneyOmitsFalsePaymentPage() throws {
        var trainer = try game([pet("Bulbasaur", hp: 1)], money: 0)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(trainer.money == 0 && trainer.battle == nil)
        #expect(!pages.contains { $0.message.contains("떨어뜨렸다") || $0.message.contains("건네주었다") })
        #expect(pages.contains { $0.defeatStage == .blackout })
    }
    @Test func simultaneousRecoilKOIsDefeatWithoutVictoryRewardOrExperience() throws {
        let active = try pet("Snorlax", level: 100, move: 38, hp: 1)
        var foe = try pet("Magikarp", level: 1, hp: 1)
        foe.status = .sleep
        var trainer = try game([active], gym: true, opponent: foe, own: ["lock-on": 2])
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(trainer.battle == nil && trainer.earnedGymBadges.isEmpty)
        #expect(trainer.money == 4200) // Lv.100 × 4 × 2 (CalcMoneyLoss)
        #expect(pages.contains { $0.message.contains("공격의 반동") })
        #expect(pages.contains { $0.defeatStage == .blackout })
        #expect(!pages.contains { $0.experienceAward != nil || $0.pokemonTransition != nil })
    }
    @Test func entryHazardKOOfLastLivingMemberUsesSameRecovery() throws {
        let outgoing = try pet("Bulbasaur", hp: 0), incoming = try pet("Squirtle", hp: 1)
        var trainer = try game([outgoing, incoming], own: ["spikes": 3])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(trainer)) as? [String: Any])
        var battle = try #require(json["battle"] as? [String: Any]); battle["pendingPlayerSwitch"] = "faint"; json["battle"] = battle
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.switchGym(to: incoming.id)) { pages.append($0) }
        #expect(trainer.battle == nil)
        #expect(pages.contains { $0.defeatStage == .blackout })
        #expect(pages.filter { $0.move != nil }.isEmpty)
        #expect(trainer.pokemon.allSatisfy { $0.hp == $0.maxHP })
    }
    @Test func temporaryFormsRestoreBeforeHPAndPPRecovery() throws {
        var active = try pet("Ditto", move: 144, hp: 1)
        let original = active
        active.beginTemporaryBattleForm(copyAllMoves: true)
        active.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        active.moves[0].pp = 1
        active.battleSpeciesName = "Snorlax"
        active.battleSubstitute = true
        var trainer = try game([active])
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.battle == nil)
        #expect(trainer.active?.temporaryBattleForm == nil)
        #expect(trainer.active?.battleAppearanceName == "Ditto")
        #expect(trainer.active?.moves.first?.moveId == 144)
        #expect(trainer.active?.moves.first?.pp == original.moves.first?.maxPP)
        #expect(trainer.active?.hp == original.maxHP)
    }

}
