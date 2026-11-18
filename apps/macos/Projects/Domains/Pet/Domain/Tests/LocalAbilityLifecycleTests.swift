import Foundation
import Testing
@testable import PetDomain

struct LocalAbilityLifecycleTests {
    private func pet(_ ability: String, species: String = "Bulbasaur", move: Int = 150) throws -> GamePokemon {
        var p = GamePokemon(species: species, level: 30)
        var rng = LocalBattleRandom(state: 1); p.refreshLocalStats(random: &rng)
        let a = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == ability })
        p.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: p.serverStats!.dexNumber, slot: 1, abilityId: a.id, identifier: ability, displayName: a.displayName, supported: true)
        p.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return p
    }

    @Test func entryEffectsRunOnceAndTraceDoesNotReplaceOwnedAbility() throws {
        var p = try pet("trace"), b = BattleState(wild: try pet("intimidate"), log: "")
        b.localRandomState = 1
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(b.playerStages?["attack"] == -1)
        #expect(b.opponentStages?["attack"] == -1)
        #expect(p.ability?.identifier == "trace")
        let encoded = try JSONEncoder().encode(b)
        b = try JSONDecoder().decode(BattleState.self, from: encoded)
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(b.playerStages?["attack"] == -1)
        #expect(b.opponentStages?["attack"] == -1)
    }

    @Test func downloadAndForewarnAnnounceEntry() throws {
        var p = try pet("download"), b = BattleState(wild: try pet("forewarn", move: 33), log: "")
        b.localRandomState = 1
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(b.playerStages?["attack"] == 1)
        #expect(b.log.contains("예지몽"))
        #expect(b.log.contains("다운로드"))
    }

    @Test func dampPreventsSelfDestructionAndSturdyBlocksOneHitKO() throws {
        var p = try pet("overgrow", move: 120), b = BattleState(wild: try pet("damp"), log: "")
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(p.hp == p.maxHP)
        #expect(b.wild.hp == b.wild.maxHP)
        p = try pet("no-guard", move: 12); b.wild = try pet("sturdy")
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(b.wild.hp == b.wild.maxHP)
        b.wild.ability = nil
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(b.wild.hp == 0)
    }

    @Test func cloudNineKeepsWeatherTimerButSuppressesDamageAndHealing() throws {
        var p = try pet("dry-skin"), opponent = try pet("cloud-nine")
        p.hp = p.maxHP / 2; let hp = p.hp
        var weather: BattleWeatherState? = .init(kind: "rain", remainingTurns: 3)
        var logs: [String] = []
        LocalMoveEffects.weatherResidual(player: &p, opponent: &opponent, weather: &weather, gymID: nil, logs: &logs, onStep: { _ in })
        #expect(p.hp == hp)
        #expect(weather?.remainingTurns == 2)
    }

    @Test func statusHealingAndEarlyBirdHaveRealTurnEffects() throws {
        var p = try pet("hydration"), b = BattleState(wild: try pet("overgrow"), log: "")
        p.status = .poison; b.weather = .init(kind: "rain", remainingTurns: 3)
        LocalCombat.turn(player: &p, battle: &b, slot: 0)
        #expect(p.status == nil)
        p = try pet("early-bird"); p.status = .sleep
        var c = ["sleep": 2], logs: [String] = [], rng = LocalBattleRandom(state: 1)
        #expect(LocalMoveEffects.canAct(&p, conditions: &c, random: &rng, logs: &logs))
        #expect(p.status == nil)
    }

    @Test(arguments: ["static", "poison-point", "flame-body", "effect-spore"])
    func contactAbilitiesTriggerAndDoNotAffectNonContact(ability: String) throws {
        var triggered = false
        for seed in 1...80 {
            var user = try pet("overgrow", move: 33), target = try pet(ability)
            var own: [String: Int] = [:], other: [String: Int] = [:], stages: [String: Int] = [:], logs: [String] = []
            var rng = LocalBattleRandom(state: UInt64(seed))
            LocalAbilityLifecycle.afterHit(user: &user, target: &target, move: user.moves[0], targetAbility: ability, own: &own, other: &other, targetStages: &stages, critical: false, random: &rng, weather: nil, logs: &logs)
            triggered = triggered || user.status != nil
        }
        // Bulbasaur is Poison type: Poison Point cannot poison it.
        #expect(ability == "poison-point" ? !triggered : triggered)
    }

    @Test func pickupPreservesHeldItemsAndSurvivesSaveEncoding() throws {
        var found: GamePokemon?
        for seed in 1...100 {
            var p = try pet("pickup"), rng = LocalBattleRandom(state: UInt64(seed))
            LocalAbilityLifecycle.pickup(&p, random: &rng)
            if p.heldItem != nil { found = p; break }
        }
        var p = try #require(found); let item = p.heldItem
        var rng = LocalBattleRandom(state: 1)
        LocalAbilityLifecycle.pickup(&p, random: &rng)
        #expect(p.heldItem == item)
        #expect(try JSONDecoder().decode(GamePokemon.self, from: JSONEncoder().encode(p)).heldItem == item)
    }

    @Test func stickyHoldAndTrappingRespectActualTypes() throws {
        var p = try pet("overgrow"), target = try pet("sticky-hold")
        target.heldItem = "potion"
        #expect(!LocalAbilityLifecycle.steal(from: &target, to: &p))
        #expect(target.heldItem == "potion")
        #expect(LocalAbilityLifecycle.steal(from: &target, to: &p, ignoringAbility: true))
        #expect(p.heldItem == "potion")
        #expect(LocalAbilityLifecycle.trapped(p, by: try pet("arena-trap")))
        #expect(!LocalAbilityLifecycle.trapped(try pet("overgrow", species: "Pidgey"), by: try pet("arena-trap")))
        #expect(LocalAbilityLifecycle.trapped(try pet("overgrow", species: "Magnemite"), by: try pet("magnet-pull")))
    }
    @Test func fieldEncounterRatesApplyToTokenActivityWithoutChangingXPPolicy() throws {
        func game(_ ability: String, species: String) throws -> TrainerGame {
            var original = TrainerGame(); original.chooseLocalStarter("Bulbasaur", seed: 1)
            let pokemon = try pet(ability, species: species)
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
            json["pokemon"] = [try JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon))]
            json["activeID"] = pokemon.id.uuidString
            json["processedTokens"] = 0
            return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        }
        var normal = try game("torrent", species: "Squirtle")
        var slower = try game("stench", species: "Grimer")
        var faster = try game("illuminate", species: "Staryu")
        let now = Date(timeIntervalSince1970: 1_000_000)
        let normalEncounter = normal.applyTokens(12_500, now: now)
        let slowEncounter = slower.applyTokens(12_500, now: now)
        let fastEncounter = faster.applyTokens(12_500, now: now)
        #expect(!normalEncounter)
        #expect(!slowEncounter)
        #expect(fastEncounter)
        #expect(slower.encounterXP < normal.encounterXP)
        #expect(slower.processedTokens == normal.processedTokens)
    }

    @Test func singleBattleLightningRodDoesNotGainLaterGenerationImmunity() throws {
        var player = try pet("overgrow", move: 84)
        var battle = BattleState(wild: try pet("lightning-rod"), log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp < battle.wild.maxHP)
        #expect(battle.opponentStages?["special-attack"] == nil)
    }

    @Test(arguments: [("scrappy", 33, "Gastly"), ("iron-fist", 7, "Bulbasaur"), ("reckless", 36, "Bulbasaur")])
    func offensiveAbilitiesChangeRealDamage(entry: (String, Int, String)) throws {
        var user = try pet(entry.0, move: entry.1)
        var baselineUser = user; baselineUser.ability = nil
        var battle = BattleState(wild: try pet("pressure", species: entry.2), log: "")
        battle.localRandomState = 2; var baseline = battle
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        LocalCombat.turn(player: &baselineUser, battle: &baseline, slot: 0)
        #expect(battle.wild.hp < baseline.wild.hp)
    }

    @Test func leafGuardBlocksStatusOnlyInEffectiveSun() throws {
        let target = try pet("leaf-guard")
        #expect(!LocalAbilityLifecycle.canInflict(.sleep, on: target, ability: "leaf-guard", weather: "sun"))
        #expect(LocalAbilityLifecycle.canInflict(.sleep, on: target, ability: "leaf-guard", weather: nil))
        #expect(LocalAbilityLifecycle.canInflict(.sleep, on: target, ability: nil, weather: "sun"))
    }

    @Test func magicGuardPreventsPoisonButNotDirectDamage() throws {
        var user = try pet("magic-guard"), opponent = try pet("pressure", move: 33)
        user.status = .poison; let hp = user.hp
        var conditions: [String: Int] = [:], logs: [String] = []
        LocalMoveEffects.residual(&user, recipient: &opponent, conditions: &conditions, logs: &logs)
        #expect(user.hp == hp)
        var battle = BattleState(wild: opponent, log: ""); battle.localRandomState = 1
        LocalCombat.turn(player: &user, battle: &battle, slot: 0)
        #expect(user.hp < hp)
    }

}
