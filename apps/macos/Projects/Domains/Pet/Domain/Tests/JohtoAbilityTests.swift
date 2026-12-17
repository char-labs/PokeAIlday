import Foundation
import Testing
@testable import PetDomain

/// The 14 abilities Johto species brought in. Rules follow pret pokeheartgold e1d5a46.
struct JohtoAbilityTests {
    static let abilityIDs: Set<Int> = [3, 21, 23, 37, 40, 45, 55, 80, 81, 82, 94, 95, 105, 119]

    private func pokemon(_ species: String = "Mew", moves: [Int] = [150], ability: String? = nil) throws -> GamePokemon {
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

    /// The opponent HP lost to one turn of the player's first move.
    private func damage(_ player: GamePokemon, against opponent: GamePokemon, weather: BattleWeatherState? = nil, seed: UInt64 = 1) -> Int {
        var player = player
        var current = battle(opponent, own: ["lock-on": 1], weather: weather, seed: seed)
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        return opponent.hp - current.wild.hp
    }

    private func entryMessages(_ player: GamePokemon, _ opponent: GamePokemon, weather: BattleWeatherState? = nil) -> (lines: [String], weather: BattleWeatherState?) {
        var current = battle(opponent, weather: weather)
        var lines: [String] = []
        LocalCombat.enter(player: player, battle: &current) { lines.append($0.message) }
        return (lines, current.weather)
    }

    @Test func everyCatalogAbilityIsSupported() {
        let identifiers = LocalBattleCatalog.abilities.abilities.map(\.identifier)
        #expect(identifiers.count == 89 && identifiers.allSatisfy(LocalAbilityEffects.supported.contains))
        let johto = LocalBattleCatalog.abilities.abilities.filter { Self.abilityIDs.contains($0.id) }
        #expect(johto.count == 14)
    }

    /// ov12_02253068: not at the end of the turn the Pokémon came in (fakeOutCount), then +1 Speed every turn.
    @Test func speedBoostRaisesSpeedFromTheSecondTurn() throws {
        var player = try pokemon(ability: "speed-boost")
        var current = battle(try pokemon("Snorlax"))
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.playerStages?["speed", default: 0] == 0)
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.playerStages?["speed"] == 1)
        #expect(current.log.contains(LocalAbilityLifecycle.abilityRaised(player, ability: "speed-boost", stat: "speed")))
        #expect(LocalMoveEffects.afterSwitch([LocalAbilityLifecycle.settledKey: 1]).isEmpty)

        var plain = try pokemon()
        var other = battle(try pokemon("Snorlax"))
        for _ in 0..<2 { LocalCombat.turn(player: &plain, battle: &other, slot: 0) }
        #expect(other.playerStages?["speed", default: 0] == 0)
    }

    /// LocalAdvancedControlEffects case 18/46: Suction Cups holds against Roar unless the user has Mold Breaker.
    @Test func suctionCupsResistsRoar() throws {
        for (ability, userAbility, forced) in [("suction-cups", nil, false), (nil, nil, true), ("suction-cups", "mold-breaker", true)] as [(String?, String?, Bool)] {
            var player = try pokemon(moves: [46], ability: userAbility)
            var current = battle(try pokemon("Snorlax", ability: ability))
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            #expect((current.opponentConditions?["forced-out"] != nil) == forced)
        }
    }

    @Test func shadowTagTrapsAllButAnotherShadowTag() throws {
        let wobbuffet = try pokemon("Wobbuffet", ability: "shadow-tag")
        #expect(LocalAbilityLifecycle.trapped(try pokemon(), by: wobbuffet))
        #expect(!LocalAbilityLifecycle.trapped(try pokemon("Wobbuffet", ability: "shadow-tag"), by: wobbuffet))
        #expect(!LocalAbilityLifecycle.trapped(try pokemon(), by: try pokemon("Wobbuffet")))
    }

    /// CalcMoveDamage: Huge Power doubles Attack, Hustle adds half; neither touches special moves.
    @Test func hugePowerAndHustleRaisePhysicalDamage() throws {
        let target = try pokemon("Snorlax")
        let plain = damage(try pokemon(moves: [70]), against: target)
        #expect(damage(try pokemon(moves: [70], ability: "huge-power"), against: target) * 10 > plain * 17)
        #expect(damage(try pokemon(moves: [70], ability: "hustle"), against: target) * 10 > plain * 13)
        #expect(damage(try pokemon(moves: [52], ability: "huge-power"), against: target) == damage(try pokemon(moves: [52]), against: target))
    }

    /// battle_controller_player.c:2511: Hustle cuts the accuracy of physical moves only.
    @Test func hustleMissesWithPhysicalMovesOnly() throws {
        func misses(_ move: Int, _ ability: String?) throws -> Int {
            var count = 0
            for seed in UInt64(1)...60 {
                var player = try pokemon(moves: [move], ability: ability)
                var current = battle(try pokemon("Snorlax"), seed: seed)
                LocalCombat.turn(player: &player, battle: &current, slot: 0)
                if current.wild.hp == current.wild.maxHP { count += 1 }
            }
            return count
        }
        #expect(try misses(70, "hustle") > 0)
        #expect(try misses(70, nil) == 0)
        #expect(try misses(52, "hustle") == 0)
    }

    @Test func magmaArmorCannotBeFrozen() throws {
        #expect(!LocalAbilityLifecycle.canInflict(.freeze, on: try pokemon("Slugma"), ability: "magma-armor", weather: nil))
        #expect(LocalAbilityLifecycle.canInflict(.freeze, on: try pokemon("Slugma"), ability: nil, weather: nil))
    }

    /// TryAbilityOnEntry case 2 and subscript_0184_SandStream: a lasting sandstorm, once.
    @Test func sandStreamRaisesALastingSandstormOnce() throws {
        let tyranitar = try pokemon("Tyranitar", ability: "sand-stream")
        let line = L10n.t("{pokemon}의 모래날림으로\n모래바람이 불기 시작했다!", ["pokemon": PokemonDisplayName.name(of: tyranitar)])
        let first = entryMessages(tyranitar, try pokemon("Snorlax"))
        #expect(first.lines == [line])
        #expect(first.weather?.kind == "sandstorm" && first.weather?.permanent == true)
        // Two Sand Stream Pokémon: only the first message.
        let both = entryMessages(tyranitar, try pokemon("Tyranitar", ability: "sand-stream"))
        #expect(both.lines.count == 1)
        // Back in a lasting sandstorm: nothing. A sandstorm from the move becomes lasting.
        #expect(entryMessages(tyranitar, try pokemon("Snorlax"), weather: first.weather).lines.isEmpty)
        let moved = entryMessages(tyranitar, try pokemon("Snorlax"), weather: .init(kind: "sandstorm", remainingTurns: 3))
        #expect(moved.lines == [line] && moved.weather?.permanent == true)
        #expect(entryMessages(try pokemon("Tyranitar"), try pokemon("Snorlax")).weather == nil)
    }

    /// The weather kind comes before Intimidate even when the Intimidate Pokémon is faster.
    @Test func entryAbilitiesFollowTheSourceOrder() throws {
        let tyranitar = try pokemon("Tyranitar", ability: "sand-stream")
        let lines = entryMessages(tyranitar, try pokemon("Electrode", ability: "intimidate")).lines
        #expect(lines.count == 2 && lines.first?.contains(LocalStatusEffect.abilityName("sand-stream")) == true)
    }

    /// subscript_0015_Flinched: Steadfast raises Speed after a flinch.
    @Test func steadfastRaisesSpeedWhenFlinching() throws {
        for ability in ["steadfast", nil] as [String?] {
            var player = try pokemon("Snorlax", ability: ability)
            var current = battle(try pokemon(moves: [252]))
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            #expect(current.log.contains(L10n.t("{name|은/는} 풀이 죽어서 움직일 수 없다!", ["name": PokemonDisplayName.name(of: player)])))
            #expect(current.playerStages?["speed", default: 0] == (ability == nil ? 0 : 1))
        }
    }

    /// Snow Cloak in hail: no hail damage, and moves aimed at it hit 80% as often unless the user has Mold Breaker.
    @Test func snowCloakHidesInHail() throws {
        let hail = BattleWeatherState(kind: "hail", remainingTurns: 5)
        var cloaked = try pokemon(ability: "snow-cloak")
        var current = battle(try pokemon("Snorlax"), weather: hail)
        LocalCombat.turn(player: &cloaked, battle: &current, slot: 0)
        #expect(cloaked.hp == cloaked.maxHP)
        var plain = try pokemon()
        current = battle(try pokemon("Snorlax"), weather: hail)
        LocalCombat.turn(player: &plain, battle: &current, slot: 0)
        #expect(plain.hp < plain.maxHP)

        func misses(_ userAbility: String?) throws -> Int {
            var count = 0
            for seed in UInt64(1)...60 {
                var player = try pokemon(moves: [70], ability: userAbility)
                var round = battle(try pokemon("Snorlax", ability: "snow-cloak"), weather: hail, seed: seed)
                LocalCombat.turn(player: &player, battle: &round, slot: 0)
                if round.log.contains(L10n.t("{name}의 공격은 빗나갔다!", ["name": PokemonDisplayName.name(of: player)])) { count += 1 }
            }
            return count
        }
        #expect(try misses(nil) > 0)
        #expect(try misses("mold-breaker") == 0)
    }

    /// Gluttony only changes the 1/4 pinch berries, which this app does not have: Sitrus still waits for half HP.
    @Test func gluttonyLeavesHalfHPBerriesAlone() throws {
        for ability in ["gluttony", nil] as [String?] {
            var pet = try pokemon(ability: ability)
            pet.heldItem = "sitrus-berry"
            pet.hp = pet.maxHP / 2 + 1
            var conditions: [String: Int] = [:], logs: [String] = []
            #expect(!LocalHeldItems.use(&pet, conditions: &conditions, logs: &logs))
            pet.hp = pet.maxHP / 2
            #expect(LocalHeldItems.use(&pet, conditions: &conditions, logs: &logs))
        }
    }

    /// Solar Power in sun: Sp. Atk × 1.5 and 1/8 of max HP lost at the end of the turn.
    @Test func solarPowerTradesHPForSpecialAttackInSun() throws {
        let sun = BattleWeatherState(kind: "sun", remainingTurns: 5)
        let target = try pokemon("Snorlax")
        let plain = damage(try pokemon(moves: [52]), against: target, weather: sun)
        #expect(damage(try pokemon(moves: [52], ability: "solar-power"), against: target, weather: sun) * 10 > plain * 13)
        var player = try pokemon(ability: "solar-power")
        var current = battle(target, weather: sun)
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(player.hp == player.maxHP - player.maxHP / 8)
        var shaded = try pokemon(ability: "solar-power")
        current = battle(target)
        LocalCombat.turn(player: &shaded, battle: &current, slot: 0)
        #expect(shaded.hp == shaded.maxHP)
    }

    /// ov12_0224E4FC.c:1056: Quick Feet with any status is ×1.5, and paralysis does not slow it.
    @Test func quickFeetIgnoresTheParalysisSlowdown() throws {
        var pet = try pokemon(ability: "quick-feet")
        #expect(LocalAbilityEffects.statusSpeedMultiplier(pet) == 1)
        pet.status = .paralysis
        #expect(LocalAbilityEffects.statusSpeedMultiplier(pet) == 1.5)
        pet.status = .burn
        #expect(LocalAbilityEffects.statusSpeedMultiplier(pet) == 1.5)
        var plain = try pokemon()
        plain.status = .paralysis
        #expect(LocalAbilityEffects.statusSpeedMultiplier(plain) == 0.25)
    }

    @Test func superLuckAddsACriticalStage() throws {
        #expect(LocalAdvancedDamageEffects.criticalStage(moveStage: 0, user: try pokemon(ability: "super-luck"), conditions: [:]) == 1)
        #expect(LocalAdvancedDamageEffects.criticalStage(moveStage: 0, user: try pokemon(), conditions: [:]) == 0)
    }

    /// TryAbilityOnEntry case 7 and subscript_0253_Frisk: the foe's held item, or nothing.
    @Test func friskNamesTheFoesHeldItem() throws {
        let stantler = try pokemon("Stantler", ability: "frisk")
        var holder = try pokemon("Snorlax")
        holder.heldItem = "leftovers"
        #expect(entryMessages(stantler, holder).lines == [L10n.t("{pokemon|은/는} 상대를 통찰해서\n{item|을/를} 찾아냈다!",
            ["pokemon": PokemonDisplayName.name(of: stantler), "item": LocalHeldItems.name("leftovers")])])
        #expect(entryMessages(stantler, try pokemon("Snorlax")).lines.isEmpty)
    }
}
