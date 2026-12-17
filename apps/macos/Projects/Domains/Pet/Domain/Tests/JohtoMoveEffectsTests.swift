import Foundation
import Testing
@testable import PetDomain

/// The 17 Johto moves that reuse existing battle handlers. Rules follow pret pokeheartgold e1d5a46
/// (effect script = app effectId − 1).
struct JohtoMoveEffectsTests {
    static let moveIDs: Set<Int> = [169, 177, 178, 186, 190, 204, 208, 211, 215, 221, 234, 284, 320, 336, 413, 425, 466]

    private func pokemon(_ species: String = "Mew", moves: [Int], ability: String? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
        pet.ability = nil
        if let ability {
            let entry = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == ability })
            pet.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: entry.id,
                                      identifier: ability, displayName: entry.displayName, supported: true)
        }
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        return pet
    }

    private func battle(_ opponent: GamePokemon, own: [String: Int] = [:], weather: BattleWeatherState? = nil, seed: UInt64 = 1) -> BattleState {
        var result = BattleState(wild: opponent, log: "")
        result.localRandomState = seed
        result.playerConditions = own; result.opponentConditions = [:]
        result.weather = weather
        return result
    }

    private func game(_ party: [GamePokemon], battle: BattleState) throws -> TrainerGame {
        let encoder = JSONEncoder()
        var json = try #require(JSONSerialization.jsonObject(with: encoder.encode(TrainerGame())) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: encoder.encode(party))
        json["activeID"] = try #require(party.first).id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: encoder.encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private struct MoveSupport: Decodable {
        struct Move: Decodable { let id: Int; let supported: Bool }
        let moves: [Move]
    }

    @Test func allSeventeenArePlayable() throws {
        let moves = LocalMoveCatalog.data.moves.filter { Self.moveIDs.contains($0.moveId ?? 0) }
        #expect(moves.count == 17 && moves.allSatisfy { LocalCombat.executable($0) })
        let support = try BattleCatalogFile<MoveSupport>("local-battle-v1").read().moves
        #expect(support.filter { Self.moveIDs.contains($0.id) }.allSatisfy { $0.supported })
    }

    /// Damage moves keep their PokeAPI-derived side effects: effect_script_0043 (crit +1), 0073 (accuracy −1),
    /// 0138 (user Defense +1), 0103 (plain hit, +1 priority), 0140 (all user stats +1).
    @Test func damageMovesCarryTheirSourceSideEffects() throws {
        func rule(_ id: Int) throws -> LocalBattleCatalog.Move { try #require(LocalBattleCatalog.battle.moves.first { $0.id == id }) }
        #expect(try rule(177).critStage == 1)
        #expect(try rule(190).statChanges.map(\.stat) == ["accuracy"] && rule(190).statChance == 50 && !rule(190).selfStats)
        #expect(try rule(211).statChanges.map(\.stat) == ["defense"] && rule(211).statChance == 10 && rule(211).selfStats)
        #expect(try rule(425).priority == 1)
        #expect(try rule(466).statChanges.count == 5 && rule(466).selfStats && rule(466).statChance == 10)
        #expect(try rule(221).ailment == "burn" && rule(221).ailmentChance == 50)
    }

    @Test func charmCottonSporeAndHowlChangeStages() throws {
        // Lock-On guarantees the 85%-accurate Cotton Spore hits.
        for (id, own) in [(204, [:]), (178, ["lock-on": 1])] as [(Int, [String: Int])] {
            var player = try pokemon(moves: [id])
            var current = battle(try pokemon("Snorlax", moves: [150]), own: own)
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            #expect(current.opponentStages?[id == 204 ? "attack" : "speed"] == -2)
        }
        // Howl is not in HGSS sSoundMoves, so a Soundproof opponent does not stop it.
        var player = try pokemon(moves: [336])
        var current = battle(try pokemon("Electrode", moves: [150], ability: "soundproof"))
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.playerStages?["attack"] == 1)
    }

    @Test func sweetKissConfusesAndGrassWhistleIsBlockedBySoundproof() throws {
        var player = try pokemon(moves: [186])
        var current = battle(try pokemon("Snorlax", moves: [150]), own: ["lock-on": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.opponentConditions?["confusion"] != nil)

        player = try pokemon(moves: [320])
        current = battle(try pokemon("Snorlax", moves: [150]), own: ["lock-on": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.wild.status == .sleep)

        player = try pokemon(moves: [320])
        current = battle(try pokemon("Electrode", moves: [150], ability: "soundproof"), own: ["lock-on": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.wild.status == nil)
        #expect(current.log.contains("방음"))
    }

    /// effect_script_0198: RECOIL_1_3 after the hit; Rock Head prevents recoil.
    @Test func braveBirdRecoilIsOneThirdAndRockHeadPreventsIt() throws {
        for ability in [nil, "rock-head"] as [String?] {
            var player = try pokemon(moves: [413], ability: ability)
            let opponent = try pokemon("Snorlax", moves: [150])
            var current = battle(opponent)
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            let damage = opponent.hp - current.wild.hp
            #expect(damage > 0)
            #expect(player.maxHP - player.hp == (ability == nil ? damage / 3 : 0))
        }
    }

    /// effect_script_0032 (Milk Drink: half) and 0132 WeatherHPRecovery (Morning Sun: sun 2/3, clear 1/2, other 1/4).
    @Test func milkDrinkAndMorningSunHeal() throws {
        let cases: [(id: Int, weather: String?, share: (Int) -> Int)] = [
            (208, nil, { $0 / 2 }), (234, "sun", { $0 * 2 / 3 }), (234, nil, { $0 / 2 }), (234, "rain", { $0 / 4 })]
        for entry in cases {
            var player = try pokemon(moves: [entry.id])
            player.hp = 1
            var current = battle(try pokemon("Snorlax", moves: [150]),
                                 weather: entry.weather.map { BattleWeatherState(kind: $0, remainingTurns: 5) })
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            #expect(player.hp == 1 + entry.share(player.maxHP))
        }
    }

    /// BtlCmd_CalcHPFalloffPower: power × HP / max HP, at least 1.
    @Test func eruptionPowerFallsWithHP() throws {
        var user = try pokemon(moves: [284])
        let target = try pokemon("Snorlax", moves: [150])
        #expect(user.maxHP % 2 == 0)
        var random = LocalBattleRandom(state: 1), logs: [String] = []
        func power() -> Int {
            LocalAdvancedDamageEffects.power(move: user.moves[0], user: user, target: target, own: [:], other: [:],
                                             ownSpeed: 1, targetSpeed: 1, random: &random, logs: &logs)
        }
        #expect(power() == 150)
        user.hp = user.maxHP / 2
        #expect(power() == 75)
    }

    /// ov12_0224B528 case 2/15: a frozen user of a THAW_AND_BURN_HIT (Flame Wheel, Sacred Fire) or RECOIL_BURN_HIT
    /// (Flare Blitz) move is never stopped by the freeze and is defrosted before it attacks.
    @Test func sacredFireThawsTheFrozenUser() throws {
        for id in [221, 172, 394] {
            for seed in UInt64(1)...12 {
                var player = try pokemon(moves: [id])
                player.status = .freeze
                var current = battle(try pokemon("Snorlax", moves: [150]), seed: seed)
                LocalCombat.turn(player: &player, battle: &current, slot: 0)
                #expect(player.status != .freeze)
                #expect(!current.log.contains("얼어붙어 있다"))
                #expect(player.moves[0].pp == player.moves[0].maxPP - 1)
            }
        }
    }

    /// subscript_0086_MeanLook, like Mean Look: the target can no longer switch out.
    @Test func spiderWebStopsSwitching() throws {
        let player = try pokemon(moves: [150])
        let bench = try pokemon("Bulbasaur", moves: [150])
        var trainer = try game([player, bench], battle: battle(try pokemon("Ariados", moves: [169])))
        #expect(!trainer.playerSwitchTrapped)
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.playerSwitchTrapped)
    }

    /// BtlCmd_TryPartyStatusRefresh and BattleIOCmd_RefreshPartyStatus: Heal Bell cures the whole party except
    /// Soundproof members (a Mold Breaker user ignores that); a Soundproof user keeps its own status.
    @Test func healBellCuresThePartyExceptSoundproofMembers() throws {
        var player = try pokemon(moves: [215])
        player.status = .burn
        var plain = try pokemon("Bulbasaur", moves: [150]); plain.status = .paralysis
        var soundproof = try pokemon("Mr. Mime", moves: [150], ability: "soundproof"); soundproof.status = .poison
        // A Soundproof opponent does not block Heal Bell, and Pressure does not raise its PP cost (RANGE_USER_SIDE).
        var trainer = try game([player, plain, soundproof],
                               battle: battle(try pokemon("Electrode", moves: [150], ability: "soundproof")))
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.pokemon.map(\.status) == [nil, nil, .poison])

        player = try pokemon(moves: [215], ability: "mold-breaker")
        trainer = try game([player, soundproof], battle: battle(try pokemon("Snorlax", moves: [150], ability: "pressure")))
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.pokemon.map(\.status) == [nil, nil])
        #expect(trainer.active?.moves[0].pp == player.moves[0].maxPP - 1)

        var deaf = try pokemon("Mr. Mime", moves: [215], ability: "soundproof"); deaf.status = .burn
        trainer = try game([deaf, plain], battle: battle(try pokemon("Snorlax", moves: [150])))
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.pokemon.map(\.status) == [.burn, nil])
        #expect(trainer.battle?.log.contains("방음") == true || trainer.message.contains("방음"))
    }
}
