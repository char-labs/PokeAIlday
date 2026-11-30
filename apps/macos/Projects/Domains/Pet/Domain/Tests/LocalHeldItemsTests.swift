import Foundation
import Testing
@testable import PetDomain

/// HGSS held-item effects for the Battle Frontier prizes (docs/specs/2026-11-30-lounge-frontier-bp.md).
struct LocalHeldItemsTests {
    private func pet(_ name: String, level: Int = 50, moves: [Int], item: String? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: name, level: level), random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        pet.heldItem = item
        return pet
    }

    /// `CheckItemGradualHPRestore`: Leftovers restore maxHP/16 at the end of the turn.
    @Test func leftoversRestoreASixteenthAtTheEndOfTheTurn() throws {
        var player = try pet("Lapras", moves: [150])
        var wild = try pet("Snorlax", moves: [150], item: "leftovers")
        wild.hp = wild.maxHP / 2
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == wild.hp + wild.maxHP / 16)
        #expect(battle.wild.heldItem == "leftovers")
    }

    /// `TryUseHeldItem` HOLD_EFFECT_HP_RESTORE: an Oran Berry restores 10 HP at half HP or less, then is gone.
    @Test func oranBerryRestoresTenAtHalfHP() throws {
        var player = try pet("Lapras", moves: [150])
        var wild = try pet("Pidgeot", moves: [150], item: "oran-berry")
        wild.hp = wild.maxHP / 2
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == wild.hp + 10)
        #expect(battle.wild.heldItem == nil)
        #expect(battle.opponentConditions?["recycle-item"] == LocalAdvancedDamageEffects.item("oran-berry")?.id)
    }

    /// `TryHeldItemNegativeEffect`: a Toxic Orb badly poisons its holder at the end of the turn and stays held.
    @Test func toxicOrbBadlyPoisonsItsHolder() throws {
        var player = try pet("Lapras", moves: [150])
        let wild = try pet("Snorlax", moves: [150], item: "toxic-orb")
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.status == .poison)
        #expect(battle.opponentConditions?["toxic"] != nil)
        #expect(battle.wild.heldItem == "toxic-orb")
    }

    /// Damage step in `battle_controller_player.c` HOLD_EFFECT_ENDURE: a Focus Sash at full HP leaves 1 HP and is used up.
    @Test func focusSashHoldsOnAtFullHP() throws {
        var player = try pet("Mewtwo", level: 100, moves: [94])
        let wild = try pet("Pidgey", level: 5, moves: [150], item: "focus-sash")
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == 1)
        #expect(battle.wild.heldItem == nil)
        #expect(battle.log.contains("버텼다"))
    }

    /// `CalcDamageOverall` and `CheckItemEffectOnUTurn` HOLD_EFFECT_HP_DRAIN_ON_ATK: Life Orb adds 30% and costs maxHP/10.
    @Test func lifeOrbBoostsDamageAndCostsATenth() throws {
        func hit(_ item: String?) throws -> (damage: Int, userHP: Int, maxHP: Int) {
            var player = try pet("Machamp", moves: [33], item: item)
            let wild = try pet("Snorlax", moves: [150])
            var battle = BattleState(wild: wild, log: "")
            battle.localRandomState = 11
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            return (wild.hp - battle.wild.hp, player.hp, player.maxHP)
        }
        let plain = try hit(nil), orb = try hit("life-orb")
        #expect(orb.damage > plain.damage)
        #expect(plain.userHP == plain.maxHP)
        #expect(orb.userHP == orb.maxHP - orb.maxHP / 10)
    }

    /// `STRUGGLE_CHECK_CHOICED`: a Choice item locks the holder into its first move until it switches out.
    @Test func choiceBandLocksTheFirstMove() throws {
        var player = try pet("Machamp", moves: [33, 150], item: "choice-band")
        let wild = try pet("Snorlax", moves: [150])
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        let moves = LocalBattleMoveAvailability.moves(pokemon: player, opponent: battle.wild,
                                                      conditions: battle.playerConditions ?? [:], opponentConditions: battle.opponentConditions ?? [:])
        let lockedOut = LocalAdvancedControlEffects.blocked(moves[1], own: battle.playerConditions ?? [:], other: [:], opponent: battle.wild)
        #expect(lockedOut)
        #expect(!LocalAdvancedControlEffects.blocked(moves[0], own: battle.playerConditions ?? [:], other: [:], opponent: battle.wild))
        #expect(LocalAdvancedControlEffects.afterSwitch(battle.playerConditions)["choice-move"] == nil)
    }

    /// `GetBattlerHeldItemEffect`: Embargo leaves a held item without effect.
    @Test func embargoIgnoresTheHeldItem() throws {
        let holder = try pet("Snorlax", moves: [150], item: "leftovers")
        #expect(LocalHeldItems.active(holder, [:]) == "leftovers")
        #expect(LocalHeldItems.active(holder, ["embargo": 3]) == nil)
    }

    /// `CalcMoveDamage` and the `ov12` speed order: the Choice items ×1.5, the Band/Glasses +10% power, Expert Belt only on super-effective hits.
    @Test func statPowerAndDamageMultipliersFollowTheirHoldEffects() throws {
        func holder(_ item: String) throws -> GamePokemon { try pet("Machamp", moves: [33], item: item) }
        #expect(LocalHeldItems.speedMultiplier(try holder("choice-scarf"), [:]) == 1.5)
        #expect(LocalHeldItems.attackMultiplier(try holder("choice-band"), [:], special: false) == 1.5)
        #expect(LocalHeldItems.attackMultiplier(try holder("choice-band"), [:], special: true) == 1)
        #expect(LocalHeldItems.attackMultiplier(try holder("choice-specs"), [:], special: true) == 1.5)
        #expect(LocalHeldItems.power(80, try holder("muscle-band"), [:], special: false) == 88)
        #expect(LocalHeldItems.power(80, try holder("muscle-band"), [:], special: true) == 80)
        #expect(LocalHeldItems.power(80, try holder("wise-glasses"), [:], special: true) == 88)
        #expect(LocalHeldItems.damageMultiplier(try holder("expert-belt"), [:], effectiveness: 2) == 1.2)
        #expect(LocalHeldItems.damageMultiplier(try holder("expert-belt"), [:], effectiveness: 1) == 1)
        #expect(LocalHeldItems.accuracyMultiplier(target: try holder("bright-powder"), [:]) == 0.9)
    }

    /// HOLD_EFFECT_SOMETIMES_PRIORITY (1 in 100/20) and HOLD_EFFECT_MAYBE_ENDURE (10%) roll only for a holder.
    @Test func quickClawAndFocusBandRollTheirOriginalChances() throws {
        let claw = try pet("Snorlax", moves: [150], item: "quick-claw"), plain = try pet("Snorlax", moves: [150])
        var random = LocalBattleRandom(state: 7), untouched = random
        #expect(!LocalHeldItems.quickClaw(plain, [:], random: &random))
        #expect(random.next(1_000_000) == untouched.next(1_000_000))
        let claws = (0..<2000).filter { _ in LocalHeldItems.quickClaw(claw, [:], random: &random) }.count
        #expect((300...500).contains(claws))
        var bands = 0
        for _ in 0..<2000 {
            var band = try pet("Snorlax", moves: [150], item: "focus-band"), conditions: [String: Int] = [:]
            if LocalHeldItems.endure(&band, conditions: &conditions, damage: band.hp, random: &random) == "focus-band" { bands += 1 }
            #expect(band.heldItem == "focus-band")
        }
        #expect((140...260).contains(bands))
    }

    /// HOLD_EFFECT_CHARGE_SKIP: Power Herb fires Razor Wind on its first turn and is used up.
    @Test func powerHerbSkipsTheChargingTurn() throws {
        var player = try pet("Pidgeot", moves: [13], item: "power-herb")
        let wild = try pet("Snorlax", moves: [150])
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.heldItem == nil)
        #expect(battle.wild.hp < wild.hp || battle.log.contains("빗나"))
        #expect(battle.playerConditions?["charging-slot"] == nil)
        #expect(battle.log.contains("힘을 모두 모았다"))
    }

    /// `TryUseHeldItem`: White Herb, Mental Herb, the status berries, Lum and Leppa.
    @Test func herbsAndBerriesCureWhatTheyCover() throws {
        func use(_ item: String, status: BattleStatus? = nil, conditions: [String: Int] = [:], stages: [String: Int] = [:],
                 emptyPP: Bool = false) throws -> (GamePokemon, [String: Int], [String: Int], Bool) {
            var holder = try pet("Snorlax", moves: [33, 150], item: item)
            holder.status = status
            if emptyPP { holder.moves[1].pp = 0 }
            var conditions = conditions, stages = stages, logs: [String] = []
            let used = LocalHeldItems.use(&holder, conditions: &conditions, stages: &stages, logs: &logs)
            return (holder, conditions, stages, used)
        }
        let white = try use("white-herb", stages: ["attack": -2, "speed": 1])
        #expect(white.3 && white.2["attack"] == 0 && white.2["speed"] == 1 && white.0.heldItem == nil)
        #expect(try !use("white-herb", stages: ["speed": 1]).3)
        let mental = try use("mental-herb", conditions: ["infatuation": 1])
        #expect(mental.3 && mental.1["infatuation"] == nil)
        for (berry, status) in [("cheri-berry", BattleStatus.paralysis), ("chesto-berry", .sleep), ("pecha-berry", .poison),
                                ("rawst-berry", .burn), ("aspear-berry", .freeze)] {
            let cured = try use(berry, status: status, conditions: ["sleep": 2, "toxic": 1])
            #expect(cured.3 && cured.0.status == nil && cured.1["sleep"] == nil, "\(berry)")
            #expect(try !use(berry, status: status == .burn ? .poison : .burn).3, "\(berry)")
        }
        let lum = try use("lum-berry", status: .burn, conditions: ["confusion": 3])
        #expect(lum.3 && lum.0.status == nil && lum.1["confusion"] == nil)
        let leppa = try use("leppa-berry", emptyPP: true)
        #expect(leppa.3 && leppa.0.moves[1].pp == min(leppa.0.moves[1].maxPP, 10))
    }

    /// `CheckItemEffectOnUTurn` HOLD_EFFECT_HP_RESTORE_ON_DMG: Shell Bell restores 1/8 of the damage dealt.
    @Test func shellBellRestoresAnEighthOfTheDamage() throws {
        var holder = try pet("Machamp", moves: [33], item: "shell-bell")
        holder.hp = holder.maxHP / 2
        let before = holder.hp
        var logs: [String] = []
        let change = LocalHeldItems.afterMove(&holder, conditions: [:], damageDealt: 80, damaging: true, logs: &logs)
        #expect(change?.after == before + 10 && holder.hp == before + 10)
    }

    /// `TryHeldItemNegativeEffect`: Flame Orb burns, but not a Fire type.
    @Test func flameOrbBurnsAllButFireTypes() throws {
        var player = try pet("Lapras", moves: [150])
        let snorlax = try pet("Snorlax", moves: [150], item: "flame-orb")
        var battle = BattleState(wild: snorlax, log: "")
        battle.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.status == .burn)
        var arcanine = BattleState(wild: try pet("Arcanine", moves: [150], item: "flame-orb"), log: "")
        arcanine.localRandomState = 3
        LocalCombat.turn(player: &player, battle: &arcanine, slot: 0)
        #expect(arcanine.wild.status == nil)
    }
}
