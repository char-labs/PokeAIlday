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

    // MARK: Stage 2 Task 4: the eight attacking moves with new rules

    static let attackMoveIDs: Set<Int> = [117, 149, 167, 217, 237, 251, 311, 369]

    @Test func theEightAttackMovesArePlayable() throws {
        let moves = LocalMoveCatalog.data.moves.filter { Self.attackMoveIDs.contains($0.moveId ?? 0) }
        #expect(moves.count == 8 && moves.allSatisfy { LocalCombat.executable($0) })
        let support = try BattleCatalogFile<MoveSupport>("local-battle-v1").read().moves
        #expect(support.filter { Self.attackMoveIDs.contains($0.id) }.allSatisfy { $0.supported })
    }

    /// BtlCmd_CalcHiddenPowerParams: bits in the order HP, Attack, Defense, Speed, Sp. Atk, Sp. Def; the app keeps
    /// IVs as HP, Attack, Defense, Sp. Atk, Sp. Def, Speed. The mystery type (9) is skipped.
    @Test func hiddenPowerFollowsTheIVs() {
        #expect(LocalAdvancedDamageEffects.hiddenPower(ivs: Array(repeating: 31, count: 6)) == (70, "dark"))
        #expect(LocalAdvancedDamageEffects.hiddenPower(ivs: Array(repeating: 30, count: 6)) == (70, "fighting"))
        #expect(LocalAdvancedDamageEffects.hiddenPower(ivs: Array(repeating: 0, count: 6)) == (30, "fighting"))
        // Only the Speed IV odd: type bits 0b001000 = 8 → 8 × 15 / 63 + 1 = 2 (flying). A Sp. Def-only odd IV
        // gives 32 → 8, steel; in the app's order these sit at index 5 and 4.
        #expect(LocalAdvancedDamageEffects.hiddenPower(ivs: [0, 0, 0, 0, 0, 1]).type == "flying")
        #expect(LocalAdvancedDamageEffects.hiddenPower(ivs: [0, 0, 0, 0, 1, 0]).type == "steel")
    }

    /// BtlCmd_Present: one byte, <102 power 40, <178 80, <204 120, otherwise heal the target by a quarter.
    @Test func presentRollsFourBands() {
        #expect([0, 101, 102, 177, 178, 203, 204, 255].map(LocalAdvancedDamageEffects.presentPower) == [40, 40, 80, 80, 120, 120, nil, nil])
    }

    /// subscript_0112_PresentHeal → subscript_0111_RecoverHp, with BATTLE_STATUS_IGNORE_TYPE_IMMUNITY.
    @Test func presentCanHealTheTarget() throws {
        var healed = false
        for seed in UInt64(1)...60 where !healed {
            var player = try pokemon(moves: [217])
            var opponent = try pokemon("Gengar", moves: [150])
            opponent.hp = 1
            var current = battle(opponent, own: ["lock-on": 1], seed: seed)
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            if current.wild.hp > 1 {
                healed = true
                #expect(current.wild.hp == 1 + opponent.maxHP / 4)
            }
        }
        #expect(healed)
    }

    /// effect_script_0088: level × (5…15) / 10, at least 1; only a type immunity stops it.
    @Test func psywaveDealsLevelBasedDamage() throws {
        var player = try pokemon(moves: [149])
        let opponent = try pokemon("Snorlax", moves: [150])
        var current = battle(opponent, own: ["lock-on": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        let damage = opponent.hp - current.wild.hp
        #expect((30 * 5 / 10...30 * 15 / 10).contains(damage))

        player = try pokemon(moves: [149])
        current = battle(try pokemon("Umbreon", moves: [150]), own: ["lock-on": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.wild.hp == current.wild.maxHP)
    }

    /// effect_script_0104: up to three kicks at 10, 20, 30 with an accuracy check before each later kick.
    @Test func tripleKickHitsUpToThreeTimes() throws {
        var player = try pokemon(moves: [167])
        var current = battle(try pokemon("Snorlax", moves: [150]), own: ["lock-on": 1])
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &current, slot: 0) { steps.append($0) }
        let kicks = try #require(steps.first { $0.move?.moveId == 167 }).hitSteps.count
        #expect((1...3).contains(kicks))
        #expect(current.log.contains(L10n.t("{count}번 맞았다!", ["count": "\(kicks)"])))
    }

    /// BtlCmd_BeatUp: one hit per party member that has HP and no status, the user always; no type chart.
    @Test func beatUpHitsOncePerHealthyPartyMember() throws {
        let player = try pokemon("Umbreon", moves: [251])
        var poisoned = try pokemon("Bulbasaur", moves: [150]); poisoned.status = .poison
        let healthy = try pokemon("Pikachu", moves: [150])
        var fainted = try pokemon("Rattata", moves: [150]); fainted.hp = 0
        var trainer = try game([player, poisoned, healthy, fainted], battle: battle(try pokemon("Snorlax", moves: [150]), own: ["lock-on": 1]))
        var steps: [LocalBattleStep] = []
        trainer.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let hits = try #require(steps.first { $0.move?.moveId == 251 }).hitSteps
        #expect(hits.count == 2)
        #expect(hits.map(\.message) == [L10n.t("{name}의 공격!", ["name": "블래키"]), L10n.t("{name}의 공격!", ["name": "피카츄"])])
        // BATTLE_STATUS_MULTI_HIT_IGNORE_MESSAGE: no "Hit N times!" line.
        #expect(!steps.contains { $0.message.contains("번 맞았다") })

        // A Ghost takes Beat Up (IGNORE_TYPE_IMMUNITY); a wild user hits alone.
        var wild = try pokemon("Umbreon", moves: [251])
        var current = battle(try pokemon("Gengar", moves: [150]))
        swap(&wild, &current.wild)
        var opponentSteps: [LocalBattleStep] = []
        var target = wild
        LocalCombat.turn(player: &target, battle: &current, slot: 0) { opponentSteps.append($0) }
        #expect(try #require(opponentSteps.first { $0.move?.moveId == 251 }).hitSteps.count == 1)
        #expect(target.hp < wild.hp)
    }

    /// BtlCmd_CalcWeatherBallParams: any weather doubles the power and sets the type; Cloud Nine leaves Normal 50.
    @Test func weatherBallFollowsTheWeather() throws {
        let move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 311 })
        let user = try pokemon(moves: [311])
        for (weather, type, power) in [(nil, "normal", 50), ("rain", "water", 100), ("sandstorm", "rock", 100), ("sun", "fire", 100), ("hail", "ice", 100)] as [(String?, String, Int)] {
            #expect(LocalAdvancedDamageEffects.type(move: move, user: user, weather: weather) == type)
            var random = LocalBattleRandom(state: 1), logs: [String] = []
            #expect(LocalAdvancedDamageEffects.power(move: move, user: user, target: user, own: [:], other: [:], ownSpeed: 1, targetSpeed: 1,
                                                     weather: weather, random: &random, logs: &logs) == power)
        }
        // Cloud Nine: the battle sees no weather, so a Water-weak Charizard in rain takes Normal damage.
        var player = try pokemon(moves: [311])
        var current = battle(try pokemon("Golduck", moves: [150], ability: "cloud-nine"), own: ["lock-on": 1],
                             weather: BattleWeatherState(kind: "rain", remainingTurns: 5))
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &current, slot: 0) { steps.append($0) }
        #expect(!current.log.contains("효과가 굉장했다") && !current.log.contains("효과가 별로인"))
    }

    /// subscript_0175_PivotMove: after the hit the user goes back when it has a healthy party member and the
    /// target's side is not out of Pokémon; stat changes are not passed on (it is an ordinary switch).
    @Test func uTurnSwitchesTheUserOutAfterTheHit() throws {
        let player = try pokemon("Scyther", moves: [369])
        let bench = try pokemon("Bulbasaur", moves: [150])
        var current = battle(try pokemon("Snorlax", moves: [33]), own: ["lock-on": 1])
        current.playerStages = ["attack": 2]
        var trainer = try game([player, bench], battle: current)
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.battle?.pendingPlayerSwitch == "u-turn")
        #expect(trainer.active?.hp == player.maxHP)
        #expect(trainer.battle?.wild.hp ?? 0 < current.wild.hp)
        trainer.performLocalCommand(.switchGym(to: bench.id))
        #expect(trainer.activeID == bench.id)
        #expect(trainer.battle?.pendingPlayerSwitch == nil)
        #expect(trainer.battle?.playerStages?["attack"] == nil)
        // The slower Snorlax still acts this turn, against the Pokémon that came in.
        #expect(trainer.active?.hp ?? 0 < bench.maxHP)
        #expect(trainer.pokemon.first { $0.id == player.id }?.hp == player.maxHP)

        // The last Pokémon just attacks.
        var alone = try game([try pokemon("Scyther", moves: [369])], battle: battle(try pokemon("Snorlax", moves: [150]), own: ["lock-on": 1]))
        alone.performLocalCommand(.strike(slot: 0))
        #expect(alone.battle?.pendingPlayerSwitch == nil && alone.battle != nil)
    }

    @Test func uTurnThatKnocksOutATrainerPokemonStillSwitchesAndTheBattleGoesOn() throws {
        let player = try pokemon("Scyther", moves: [369])
        let bench = try pokemon("Bulbasaur", moves: [150])
        var opponent = try pokemon("Rattata", moves: [150]); opponent.hp = 1
        let opponentBench = try pokemon("Squirtle", moves: [150])
        var current = battle(opponent, own: ["lock-on": 1])
        current.gym = .init(gymId: "boulder", remainingOpponents: [opponentBench], opponentCount: 2)
        var trainer = try game([player, bench], battle: current)
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.battle?.wild.hp == 0)
        #expect(trainer.battle?.pendingPlayerSwitch == "u-turn")
        trainer.performLocalCommand(.switchGym(to: bench.id))
        #expect(trainer.activeID == bench.id)
        #expect(trainer.battle?.wild.id == opponentBench.id)
        #expect(trainer.battle?.pendingPlayerSwitch == nil && trainer.battle?.gym?.awaitingSwitch != true)

        // Knocking out the last trainer Pokémon wins without a switch.
        var last = try pokemon("Rattata", moves: [150]); last.hp = 1
        var final = battle(last, own: ["lock-on": 1])
        final.gym = .init(gymId: "boulder", remainingOpponents: [], opponentCount: 1)
        var winner = try game([try pokemon("Scyther", moves: [369]), bench], battle: final)
        winner.performLocalCommand(.strike(slot: 0))
        #expect(winner.battle == nil)
    }

    /// The opposing trainer's U-turn: it goes back and another of its Pokémon comes in; a wild user just attacks.
    @Test func opposingUTurnBringsInTheTrainersNextPokemon() throws {
        let player = try pokemon("Snorlax", moves: [150])
        let opponent = try pokemon("Scyther", moves: [369])
        let opponentBench = try pokemon("Squirtle", moves: [150])
        var current = battle(opponent)
        current.gym = .init(gymId: "boulder", remainingOpponents: [opponentBench], opponentCount: 2)
        current.opponentStages = ["attack": 2]
        var trainer = try game([player], battle: current)
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.battle?.wild.id == opponentBench.id)
        #expect(trainer.battle?.opponentStages?["attack"] == nil)

        let wildScyther = try pokemon("Scyther", moves: [369])
        var wild = try game([try pokemon("Snorlax", moves: [150]), try pokemon("Bulbasaur", moves: [150])], battle: battle(wildScyther))
        wild.performLocalCommand(.strike(slot: 0))
        #expect(wild.battle?.wild.id == wildScyther.id && wild.battle?.pendingOpponentSwitch == nil)
        #expect(wild.battle?.opponentConditions?["u-turn"] == nil)
    }

    /// Bide (effect_script_0026, subscript_0035/0036): two turns storing, then twice the damage taken; it can
    /// fail with nothing stored. The state is part of the battle, so it survives a save and reload.
    @Test func bideReturnsDoubleTheDamageAcrossAReload() throws {
        // Bide has +1 priority, so Snorlax acts first every turn: the store starts empty (BSCRIPT_VAR_ATTACKER_STORED_DAMAGE
        // = 0) before Rattata's turn-1 hit, and the release on turn 3 comes before that turn's hit.
        let player = try pokemon("Snorlax", moves: [117, 33])
        var trainer = try game([player], battle: battle(try pokemon("Rattata", moves: [33])))
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.battle?.playerConditions?["locked-move"] == 117)
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(trainer))
        // The locked Bide continues whatever slot is chosen.
        trainer.performLocalCommand(.strike(slot: 1))
        let name = PokemonDisplayName.name(of: player)
        #expect(trainer.battle?.log.contains(L10n.t("{name|은/는} 참고 있다!", ["name": name])) == true)
        let opponentHP = try #require(trainer.battle?.wild.hp)
        let stored = player.maxHP - (trainer.active?.hp ?? 0)
        trainer.performLocalCommand(.strike(slot: 1))
        #expect(stored > 0)
        #expect(trainer.battle?.log.contains(L10n.t("{name|은/는} 참았던 에너지를 방출했다!", ["name": name])) == true)
        #expect(opponentHP - (trainer.battle?.wild.hp ?? 0) == min(opponentHP, 2 * stored))
        #expect(trainer.battle?.playerConditions?["locked-move"] == nil)
        #expect(trainer.active?.moves[0].pp == player.moves[0].maxPP - 1)

        var idle = try game([try pokemon("Snorlax", moves: [117])], battle: battle(try pokemon("Rattata", moves: [150])))
        for _ in 0..<3 { idle.performLocalCommand(.strike(slot: 0)) }
        #expect(idle.battle?.log.contains(L10n.t("그러나 실패했다!")) == true)
        #expect(idle.battle?.wild.hp == idle.battle?.wild.maxHP)
    }

    // MARK: Task 5 status moves

    static let statusMoveIDs: Set<Int> = [166, 220, 273, 373, 375, 377, 379]

    @Test func theSevenStatusMovesArePlayable() throws {
        let moves = LocalMoveCatalog.data.moves.filter { Self.statusMoveIDs.contains($0.moveId ?? 0) }
        #expect(moves.count == 7 && moves.allSatisfy { LocalCombat.executable($0) })
        let support = try BattleCatalogFile<MoveSupport>("local-battle-v1").read().moves
        #expect(support.filter { Self.statusMoveIDs.contains($0.id) }.allSatisfy { $0.supported })
    }

    /// BtlCmd_TrySketch: the target's last move replaces Sketch for good, with full base PP.
    @Test func sketchCopiesTheTargetsLastMoveForGood() throws {
        var smeargle = GamePokemon(species: "Smeargle", level: 30)
        var random = LocalBattleRandom(state: 3)
        smeargle.refreshLocalStats(random: &random)
        #expect(smeargle.moves.map(\.moveId) == [166])
        var current = battle(try pokemon("Snorlax", moves: [33]))
        current.opponentConditions = ["last-used-move": 33]
        var trainer = try game([smeargle], battle: current)
        trainer.performLocalCommand(.strike(slot: 0))
        let tackle = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 33 })
        #expect(trainer.active?.moves.map(\.moveId) == [33])
        #expect(trainer.active?.moves.first?.pp == tackle.maxPP)
        trainer.restoreLocalBattleParty(trainer.battle)
        let kept = try #require(trainer.pokemon.first)
        #expect(kept.moves.map(\.moveId) == [33] && kept.followsGameRules)
    }

    @Test func sketchFailsOnStruggleSketchChatterOrAKnownMove() throws {
        for (last, moves) in [(165, [166]), (166, [166]), (448, [166]), (33, [166, 33])] {
            var player = try pokemon("Smeargle", moves: moves)
            var current = battle(try pokemon("Snorlax", moves: [150]))
            current.opponentConditions = ["last-used-move": last]
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            #expect(player.moves.map(\.moveId) == moves)
            #expect(current.log.contains(L10n.t("그러나 실패했다!")))
        }
    }

    /// subscript_0077_PainSplit.
    @Test func painSplitAveragesTheHP() throws {
        var player = try pokemon(moves: [220])
        var opponent = try pokemon("Snorlax", moves: [150])
        opponent.hp = 10
        var current = battle(opponent)
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        let average = (player.maxHP + 10) / 2
        #expect(player.hp == average && current.wild.hp == average)
    }

    /// BtlCmd_TryWish and UFC_STATE_WISH: half the max HP at the end of the next turn; a second Wish meanwhile fails.
    @Test func wishHealsAtTheEndOfTheNextTurnAndSurvivesASwitch() throws {
        var player = try pokemon(moves: [273])
        player.hp = 1
        var current = battle(try pokemon("Snorlax", moves: [150]))
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(player.hp == 1 && current.playerConditions?["wish"] == 1)
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.log.contains(L10n.t("그러나 실패했다!")))
        #expect(current.log.contains(L10n.t("희망사항이 이루어졌다!")))
        #expect(player.hp == 1 + player.maxHP / 2)
        #expect(LocalMoveEffects.afterSwitch(["wish": 1])["wish"] == 1)
    }

    /// subscript_0218_EmbargoStart / 0173_HealBlockStart: five turns each, then the end message.
    @Test func embargoAndHealBlockLastFiveTurns() throws {
        var player = try pokemon(moves: [373, 377, 150])
        var opponent = try pokemon("Snorlax", moves: [150])
        opponent.heldItem = "leftovers"
        opponent.hp = 10
        var current = battle(opponent, own: ["lock-on": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.opponentConditions?["embargo"] == 4)
        #expect(current.wild.hp == 10)
        current.playerConditions?["lock-on"] = 1
        LocalCombat.turn(player: &player, battle: &current, slot: 1)
        #expect(current.opponentConditions?["heal-block"] == 4)
        current.playerConditions?["lock-on"] = 1
        LocalCombat.turn(player: &player, battle: &current, slot: 1)
        let name = PokemonDisplayName.name(of: opponent)
        #expect(current.log.contains(L10n.t("{targetName}에게는 통하지 않았다!", ["targetName": L10n.t("야생 {pokemon}", ["pokemon": name])])))
        // Embargo came on turn 1 and ends after turn 5; Heal Block came on turn 2 and ends after turn 6.
        for _ in 0..<2 { LocalCombat.turn(player: &player, battle: &current, slot: 2) }
        #expect(current.opponentConditions?["embargo"] == nil)
        #expect(current.log.contains(L10n.t("{name|은/는} 다시 도구를 사용할 수 있게 되었다!", ["name": name])))
        LocalCombat.turn(player: &player, battle: &current, slot: 2)
        #expect(current.opponentConditions?["heal-block"] == nil)
        #expect(current.log.contains(L10n.t("{name}의 회복봉인 효과가 풀렸다!", ["name": name])))
    }

    /// BtlCmd_TryPyschoShift + subscript_0118_PsychoShift.
    @Test func psychoShiftPassesTheUsersStatus() throws {
        var player = try pokemon(moves: [375])
        player.status = .poison
        var current = battle(try pokemon("Snorlax", moves: [150]), own: ["lock-on": 1, "toxic": 3])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(player.status == nil && current.playerConditions?["toxic"] == nil)
        #expect(current.wild.status == .poison && current.opponentConditions?["toxic"] != nil)

        // No status of its own, a target that already has one, or a target that cannot get it: it fails.
        for (status, species, targetStatus) in [(nil, "Snorlax", nil), (.burn, "Snorlax", .paralysis), (.burn, "Charmander", nil)] as [(BattleStatus?, String, BattleStatus?)] {
            var user = try pokemon(moves: [375])
            user.status = status
            var target = try pokemon(species, moves: [150])
            target.status = targetStatus
            var failed = battle(target, own: ["lock-on": 1])
            LocalCombat.turn(player: &user, battle: &failed, slot: 0)
            #expect(user.status == status && failed.wild.status == targetStatus)
        }
    }

    /// subscript_0162_PowerTrick, and its Baton Pass hand-over (overlay_12_0224E4FC.c:1853).
    @Test func powerTrickSwapsAttackAndDefenseAndPassesByBatonPass() throws {
        let shuckle = try pokemon("Shuckle", moves: [379, 226])
        let original = try #require(shuckle.serverStats?.values)
        var player = shuckle
        var current = battle(try pokemon("Snorlax", moves: [150]))
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(player.serverStats?.values[1] == original[2] && player.serverStats?.values[2] == original[1])
        #expect(current.playerConditions?["power-trick"] == 1)
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(player.serverStats?.values == original && current.playerConditions?["power-trick"] == nil)
        player.restoreTemporaryBattleForm()
        #expect(player.serverStats?.values == original)

        let bench = try pokemon("Onix", moves: [150])
        let benchStats = try #require(bench.serverStats?.values)
        var trainer = try game([shuckle, bench], battle: battle(try pokemon("Snorlax", moves: [150])))
        trainer.performLocalCommand(.strike(slot: 0))
        trainer.performLocalCommand(.strike(slot: 1))
        #expect(trainer.battle?.pendingPlayerSwitch == "baton-pass")
        trainer.performLocalCommand(.switchGym(to: bench.id))
        #expect(trainer.activeID == bench.id)
        #expect(trainer.active?.serverStats?.values[1] == benchStats[2] && trainer.active?.serverStats?.values[2] == benchStats[1])
        #expect(trainer.pokemon.first { $0.id == shuckle.id }?.serverStats?.values == original)
    }
}
