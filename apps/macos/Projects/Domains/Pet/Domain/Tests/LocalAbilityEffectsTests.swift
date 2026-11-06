import Foundation
import Testing
@testable import PetDomain

struct LocalAbilityEffectsTests {
    private func pokemon(_ ability: String, move: Int = 22, species: String = "Bulbasaur") throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var rng = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &rng)
        let entry = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == ability })
        pet.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: entry.id,
                                  identifier: ability, displayName: entry.displayName, supported: false)
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    @Test(arguments: [("overgrow", "grass"), ("blaze", "fire"), ("torrent", "water"), ("swarm", "bug")])
    func lowHPBoostBoundary(entry: (String, String)) throws {
        var pet = try pokemon(entry.0)
        pet.hp = pet.maxHP / 3
        #expect(LocalAbilityEffects.lowHPBoost(pet, type: entry.1) == 1.5)
        #expect(LocalAbilityEffects.lowHPBoost(pet, type: "normal") == 1)
        pet.hp += 1
        #expect(LocalAbilityEffects.lowHPBoost(pet, type: entry.1) == 1)
        pet.hp = 0
        #expect(LocalAbilityEffects.lowHPBoost(pet, type: entry.1) == 1)
    }

    @Test func overgrowActuallyIncreasesDamageAndReloadIsDeterministic() throws {
        var low = try pokemon("overgrow")
        low.hp = low.maxHP / 3
        var healthy = low; healthy.hp = healthy.maxHP
        var battle = BattleState(wild: try pokemon("pressure", move: 150), log: "")
        battle.localRandomState = 9
        var comparison = battle
        let hp = battle.wild.hp
        var replay = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        var replayPlayer = low
        LocalCombat.turn(player: &low, battle: &battle, slot: 0)
        LocalCombat.turn(player: &healthy, battle: &comparison, slot: 0)
        LocalCombat.turn(player: &replayPlayer, battle: &replay, slot: 0)
        #expect(hp - battle.wild.hp > hp - comparison.wild.hp)
        #expect(battle == replay)
        #expect(low == replayPlayer)
        #expect(low.moves[0].pp == low.moves[0].maxPP - 2)
    }

    @Test func immunityAndMoldBreakerUseRealStatusApplication() throws {
        var user = try pokemon("compound-eyes", move: 86)
        var battle = BattleState(wild: try pokemon("limber", move: 150), log: "")
        battle.localRandomState = 9
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        #expect(battle.wild.status == nil)
        user = try pokemon("mold-breaker", move: 86)
        battle.localRandomState = 9
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        #expect(battle.wild.status == .paralysis)
    }

    @Test func statDropImmunityAndSelfMovesUnderPressure() throws {
        var user = try pokemon("overgrow", move: 45)
        var battle = BattleState(wild: try pokemon("clear-body", move: 150), log: "")
        battle.localRandomState = 9
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        #expect(battle.opponentStages?["attack"] == nil)
        user = try pokemon("overgrow", move: 74)
        battle.wild = try pokemon("pressure", move: 150)
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        #expect(user.moves[0].pp == user.moves[0].maxPP - 1)
        #expect(battle.playerStages?["special-attack"] == 1)
    }

    @Test func savedAbilitySupportRefreshDoesNotChangePokemon() throws {
        var pet = try pokemon("overgrow")
        let before = pet
        pet.refreshLocalAbilitySupport()
        #expect(pet.ability?.supported == true)
        #expect(pet.ability?.identifier == before.ability?.identifier)
        #expect(pet.ability?.slot == before.ability?.slot)
        #expect(pet.hp == before.hp)
        #expect(pet.serverStats == before.serverStats)
        #expect(pet.moves == before.moves)
        #expect(pet.progression == before.progression)
    }

    @Test func modifiersAndImmunityCoverage() throws {
        #expect(LocalAbilityEffects.speedMultiplier(try pokemon("swift-swim"), weather: "rain") == 2)
        #expect(LocalAbilityEffects.speedMultiplier(try pokemon("chlorophyll"), weather: "sun") == 2)
        #expect(LocalAbilityEffects.speedMultiplier(try pokemon("chlorophyll"), weather: "rain") == 1)
        #expect(LocalAbilityEffects.powerMultiplier(try pokemon("technician"), type: "normal", power: 60) == 1.5)
        #expect(LocalAbilityEffects.powerMultiplier(try pokemon("technician"), type: "normal", power: 61) == 1)
        #expect(LocalAbilityEffects.effectChance(30, user: try pokemon("serene-grace")) == 60)
        for (status, ability) in [(BattleStatus.sleep, "insomnia"), (.sleep, "vital-spirit"), (.poison, "immunity"), (.burn, "water-veil"), (.paralysis, "limber")] {
            #expect(LocalAbilityEffects.prevents(status, ability: ability))
            #expect(!LocalAbilityEffects.prevents(status, ability: nil))
        }
    }
    @Test(arguments: ["adaptability", "technician", "guts", "tinted-lens", "thick-fat", "filter", "rock-head", "skill-link"])
    func damageAbilitiesChangeActualTurn(ability: String) throws {
        let move = ability == "rock-head" ? 36 : ability == "skill-link" ? 42 : ability == "thick-fat" ? 52 : 22
        var user = try pokemon("overgrow", move: move)
        var target = try pokemon("pressure", move: 150, species: ability == "filter" ? "Magikarp" : "Bulbasaur")
        let defensive = ["thick-fat", "filter"].contains(ability)
        var baselineUser = user
        var baseline = BattleState(wild: target, log: ""); baseline.localRandomState = 9
        if defensive { target.ability = try pokemon(ability).ability }
        else { user.ability = try pokemon(ability).ability }
        if ability == "guts" { user.status = .burn; baselineUser.status = .burn }
        var battle = BattleState(wild: target, log: ""); battle.localRandomState = 9
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        LocalCombat.turn(player: &baselineUser, battle: &baseline, slot: 0)
        if ability == "rock-head" { #expect(user.hp > baselineUser.hp) }
        else if defensive { #expect(battle.wild.hp > baseline.wild.hp) }
        else { #expect(battle.wild.hp < baseline.wild.hp) }
    }

    @Test func drySkinWeatherHealsAndHurtsWithoutReviving() throws {
        var pet = try pokemon("dry-skin")
        var opponent = try pokemon("overgrow")
        pet.hp = pet.maxHP / 2
        let hp = pet.hp
        var weather: BattleWeatherState? = .init(kind: "rain", remainingTurns: 2)
        var logs: [String] = []
        LocalMoveEffects.weatherResidual(player: &pet, opponent: &opponent, weather: &weather, gymID: nil, logs: &logs, onStep: { _ in })
        #expect(pet.hp == hp + pet.maxHP / 8)
        weather = .init(kind: "sun", remainingTurns: 2)
        LocalMoveEffects.weatherResidual(player: &pet, opponent: &opponent, weather: &weather, gymID: nil, logs: &logs, onStep: { _ in })
        #expect(pet.hp == hp)
        pet.hp = 0; weather = .init(kind: "rain", remainingTurns: 2)
        LocalMoveEffects.weatherResidual(player: &pet, opponent: &opponent, weather: &weather, gymID: nil, logs: &logs, onStep: { _ in })
        #expect(pet.hp == 0)
    }

}
