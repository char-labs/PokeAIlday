import Foundation
import Testing
@testable import PetDomain

struct LocalAdvancedControlEffectsTests {
    private func move(_ id: Int) throws -> GameMove {
        // Fly is a source-known Gravity/SleepTalk exclusion but an HM, absent
        // from the Kanto level-up-only gameplay catalogue used by these fixtures.
        if id == 19 { return GameMove(name:"Fly",power:90,pp:15,maxPP:15,moveId:19,type:"flying",damageClass:"physical") }
        return try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })
    }
    private func pokemon(_ species: String = "Pikachu") -> GamePokemon {
        var pet = GamePokemon(species:species,level:30), random = LocalBattleRandom(state:1)
        pet.refreshLocalStats(random:&random); return pet
    }
    private func apply(_ id: Int, user: inout GamePokemon, target: inout GamePokemon,
                       own: inout [String:Int], other: inout [String:Int],
                       stages: inout [String:Int], targetStages: inout [String:Int], trainer: Bool = false) -> [String] {
        var random = LocalBattleRandom(state:5), logs: [String] = []
        #expect(LocalAdvancedControlEffects.apply(id:id,user:&user,target:&target,own:&own,other:&other,
            ownStages:&stages,otherStages:&targetStages,random:&random,logs:&logs,trainerBattle:trainer))
        return logs
    }
    @Test func substituteCostsQuarterCannotKOAndConsumesExcessDamageWithoutOverflow() {
        var user = pokemon(), target = pokemon("Magikarp")
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        let cost = max(1,user.maxHP / 4)
        user.hp = cost
        #expect(apply(164,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages) == ["그러나 실패했다!"])
        user.hp = cost + 1; own["trap"] = 3
        _ = apply(164,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(user.hp == 1 && own["substitute-hp"] == cost && own["trap"] == nil)
        #expect(LocalAdvancedControlEffects.substituteDamage(cost + 100,conditions:&own) == 0)
        #expect(own["substitute-hp"] == nil && user.hp == 1)
    }
    @Test func disableEncoreSpiteUseActualLastMoveAndExpireTogetherWithTheirTimers() throws {
        var user = pokemon(), target = pokemon("Magikarp")
        target.moves = [try move(33)]
        var own: [String:Int] = [:], other = ["last-used-move":33], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        _ = apply(50,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        _ = apply(227,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect((3...6).contains(other["disable-turns"] ?? 0))
        #expect((3...7).contains(other["encore-turns"] ?? 0))
        let oldPP = target.moves[0].pp
        _ = apply(180,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(target.moves[0].pp == max(0,oldPP - 4))
        var random = LocalBattleRandom(state:0), logs: [String] = []
        for _ in 0..<7 { LocalAdvancedControlEffects.endTurn(&target,conditions:&other,random:&random,logs:&logs) }
        #expect(other["disable"] == nil && other["encore"] == nil)
    }
    @Test func mimicStartsAtFivePPAndRestoresOnlyCopiedSlotWithoutRefundingOtherPP() throws {
        var user = pokemon(), target = pokemon("Magikarp")
        user.moves = [try move(102),try move(33)]; target.moves = [try move(182)]
        let original = user.moves
        #expect(LocalAdvancedControlEffects.mimic(user:&user,target:target,lastMove:182))
        #expect(user.moves[0].moveId == 182 && user.moves[0].pp == 5)
        user.moves[1].pp -= 2
        user.restoreTemporaryBattleForm()
        #expect(user.moves[0] == original[0])
        #expect(user.moves[1].pp == original[1].pp - 2)
    }
    @Test func sleepTalkUsesItsOwnSourceExclusionTableAndIgnoresCalledMovesPP() throws {
        var user = pokemon(), target = pokemon("Magikarp"), random = LocalBattleRandom(state:0)
        user.status = .sleep; user.moves = [try move(214),try move(182)]
        user.moves[1].pp = 0
        #expect(LocalAdvancedControlEffects.calledMove(id:214,user:user,target:target,own:[:],other:[:],random:&random)?.moveId == 182)
        #expect(LocalAdvancedControlEffects.calledMove(id:214,user:user,target:target,own:["disable":182],other:[:],random:&random) == nil)
        user.moves = [try move(214),try move(19)]
        #expect(LocalAdvancedControlEffects.calledMove(id:214,user:user,target:target,own:[:],other:[:],random:&random) == nil)
        target.moves = [try move(33)]
        #expect(LocalAdvancedControlEffects.calledMove(id:119,user:user,target:target,own:[:],other:["last-used-move":33],random:&random) == nil)
        #expect(LocalAdvancedControlEffects.calledMove(id:119,user:user,target:target,own:["mirror-move":33],other:[:],random:&random)?.moveId == 33)
    }
    @Test func pinnedMoveFlagsKeepProtectMagicCoatAndMirrorMoveIndependent() {
        #expect(LocalBattleMoveFlags.affectedByProtect(33))
        #expect(!LocalBattleMoveFlags.reflectable(33))
        #expect(LocalBattleMoveFlags.reflectable(45) && LocalBattleMoveFlags.mirrorable(45))
        #expect(!LocalBattleMoveFlags.mirrorable(74) && LocalBattleMoveFlags.snatchable(74))
        #expect(!LocalBattleMoveFlags.affectedByProtect(182))
        #expect(!LocalBattleMoveFlags.mirrorable(-1) && !LocalBattleMoveFlags.reflectable(468))
    }
    @Test func gravityGroundsFlyingForHazardsAndPoisonTypeAbsorbsToxicSpikes() {
        var flying = pokemon("Pidgeot"), poison = pokemon("Bulbasaur")
        var side = ["spikes":3,"toxic-spikes":2], logs: [String] = []
        let hp = flying.hp
        LocalAdvancedControlEffects.enter(&flying,side:&side,logs:&logs)
        #expect(flying.hp == hp && flying.status == nil)
        side["gravity"] = 4
        LocalAdvancedControlEffects.enter(&flying,side:&side,logs:&logs)
        #expect(flying.hp == hp - max(1,flying.maxHP / 4) && flying.status == .poison)
        LocalAdvancedControlEffects.enter(&poison,side:&side,logs:&logs)
        #expect(side["toxic-spikes"] == nil && poison.status == nil)
    }
    @Test func batonPassCarriesOnlySourceVolatilesWhileNormalSwitchKeepsSideFields() {
        let conditions = ["ability-suppressed":1,"ability-override":15,"mud-sport":1,"magnet-rise":3,"perish":2,"substitute-hp":10,
                          "taunt":4,"spikes":2,"tailwind":2,"gravity":4,"transformed":1]
        let baton = LocalAdvancedControlEffects.afterBatonPass(conditions)
        #expect(baton["ability-suppressed"] == 1 && baton["magnet-rise"] == 3 && baton["substitute-hp"] == 10)
        #expect(baton["ability-override"] == nil && baton["taunt"] == nil && baton["transformed"] == nil)
        let normal = LocalAdvancedControlEffects.afterSwitch(conditions)
        #expect(normal["spikes"] == 2 && normal["tailwind"] == 2 && normal["gravity"] == 4)
        #expect(normal["perish"] == nil && normal["ability-suppressed"] == nil)
    }
    @Test func yawnPerishAndNightmareResolveAtSourceEndTurnAndDoNotRevive() {
        var pet = pokemon(), conditions = ["yawn":2], random = LocalBattleRandom(state:0), logs: [String] = []
        LocalAdvancedControlEffects.endTurn(&pet,conditions:&conditions,random:&random,logs:&logs)
        #expect(pet.status == nil && conditions["yawn"] == 1)
        LocalAdvancedControlEffects.endTurn(&pet,conditions:&conditions,random:&random,logs:&logs)
        #expect(pet.status == .sleep && conditions["yawn"] == nil)
        conditions["nightmare"] = 1; conditions["perish"] = 1
        LocalAdvancedControlEffects.endTurn(&pet,conditions:&conditions,random:&random,logs:&logs)
        #expect(pet.hp == 0 && conditions["perish"] == nil)
        LocalAdvancedControlEffects.endTurn(&pet,conditions:&conditions,random:&random,logs:&logs)
        #expect(pet.hp == 0)
    }
    @Test func sourceFieldRestrictionsBlockGravityMovesAndHealingButNotGroundAttacks() throws {
        let target = pokemon("Magikarp")
        #expect(LocalAdvancedControlEffects.blocked(try move(19),own:["gravity":4],other:[:],opponent:target))
        #expect(LocalAdvancedControlEffects.blocked(try move(355),own:["heal-block":3],other:[:],opponent:target))
        #expect(!LocalAdvancedControlEffects.blocked(try move(89),own:["gravity":4],other:[:],opponent:target))
    }
}
