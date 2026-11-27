import Foundation
import Testing
@testable import PetDomain

struct LocalAdvancedSupportEffectsTests {
    private func pokemon(_ name: String, level: Int = 30) -> GamePokemon {
        var pet = GamePokemon(species:name,level:level), random = LocalBattleRandom(state:1)
        pet.refreshLocalStats(random:&random); return pet
    }
    private func run(_ id: Int, user: inout GamePokemon, target: inout GamePokemon,
                     own: inout [String:Int], other: inout [String:Int],
                     stages: inout [String:Int], targetStages: inout [String:Int]) -> [String] {
        var random = LocalBattleRandom(state:9), logs: [String] = []
        #expect(LocalAdvancedSupportEffects.apply(id:id,user:&user,target:&target,own:&own,other:&other,
            ownStages:&stages,otherStages:&targetStages,random:&random,logs:&logs))
        return logs
    }
    @Test func transformCopiesBattleAttributesButKeepsIdentityHPLevelAndOriginalName() throws {
        var user = pokemon("Ditto",level:20), target = pokemon("Charizard",level:50)
        let original = user, hp = 7
        user.hp = hp; target.status = .burn
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages = ["attack":3]
        _ = run(144,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(user.name == "Ditto" && user.battleAppearanceName == "Charizard")
        #expect(user.id == original.id && user.progression.profile.level == 20 && user.hp == hp && user.status == nil)
        #expect(user.maxHP == original.maxHP)
        #expect(original.baseCatchRate == 35 && user.baseCatchRate == 45)
        #expect(user.serverStats?.values.dropFirst() == target.serverStats?.values.dropFirst())
        #expect(user.moves.allSatisfy { $0.pp == min(5,$0.maxPP) })
        #expect(stages == targetStages && user.battleTypes == LocalBattleCatalog.types(target))
        user.heldItem = "oran-berry"; user.status = .poison
        user.restoreTemporaryBattleForm()
        #expect(user.name == original.name && user.battleAppearanceName == original.name)
        #expect(user.serverStats == original.serverStats && user.moves == original.moves)
        #expect(user.baseCatchRate == 35)
        #expect(user.hp == hp && user.status == .poison && user.heldItem == "oran-berry")
    }
    @Test func captureOfTransformedDittoUsesCopiedRateAndStoresDitto() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 1)
        var ditto = pokemon("Ditto"), target = pokemon("Mewtwo")
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        _ = run(144,user:&ditto,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        game.battle = BattleState(wild: ditto, log: "")
        var attempt: CaptureResolution?
        game.performLocalCommand(.capture(ball: .pokeBall), seed: 12) { step in
            if let result = step.capture?.result { attempt = result }
        }
        #expect(attempt?.modifiedCatchValue == 1)
        #expect(attempt?.success == false)
        game.inventory.add(.masterBall)
        game.performLocalCommand(.capture(ball: .masterBall))
        let caught = try #require(game.pokemon.first { $0.id == ditto.id })
        #expect(caught.battleAppearanceName == "Ditto" && caught.baseCatchRate == 35)
        #expect(game.wildCaughtUniqueSpecies.isEmpty)
    }

    @Test func temporaryFormRoundTripsAndExperienceRefreshDoesNotEraseCopiedStats() throws {
        var user = pokemon("Ditto",level:5), target = pokemon("Charizard",level:80)
        let stats = try #require(target.serverStats)
        target.serverStats = .init(catalogVersion:stats.catalogVersion,dexNumber:stats.dexNumber,ivs:stats.ivs,nature:stats.nature,
            values:[stats.values[0],999,998,997,996,995],captureRate:stats.captureRate)
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        _ = run(144,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        user = try JSONDecoder().decode(GamePokemon.self,from:JSONEncoder().encode(user))
        let level = user.progression.profile.level
        _ = user.grantBattleExperience(amount:100000)
        #expect(user.progression.profile.level > level)
        #expect(user.serverStats?.values[1] == 999)
        user.restoreTemporaryBattleForm()
        #expect(user.serverStats?.values[1] != 999)
        #expect(user.serverStats?.values[0] == user.maxHP && user.battleTypes == nil)
    }
    @Test func conversionUsesOwnMoveTypesAndConversionTwoRequiresActualReceivedHit() throws {
        var user = pokemon("Porygon"), target = pokemon("Squirtle")
        user.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 160 }),try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 52 })]
        var own: [String:Int] = [:], other = ["last-used-move":55], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        _ = run(160,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(LocalBattleCatalog.types(user) == ["fire"])
        #expect(run(176,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages).contains("그러나 실패했다!"))
        own["last-hit-move"] = 55
        _ = run(176,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(LocalBattleCatalog.effectiveness(type:"water",against:user) < 1)
    }
    @Test func singleBattleSupportTimersAndOneTurnFieldsHaveSourceLifetimes() {
        var user = pokemon("Pidgeot"), target = pokemon("Bulbasaur")
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        #expect(run(270,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages) == ["그러나 실패했다!"])
        _ = run(366,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        _ = run(393,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(own["tailwind"] == 3 && own["magnet-rise"] == 5)
        _ = run(356,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(own["gravity"] == 5 && other["gravity"] == 5 && own["magnet-rise"] == nil)
        #expect(LocalAdvancedSupportEffects.grounded(user,conditions:own))
        _ = run(277,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        LocalAdvancedSupportEffects.prepareRound(&own)
        #expect(own["magic-coat"] == nil && own["gravity"] == 5)
        for _ in 0..<3 { LocalAdvancedSupportEffects.endTurn(&own) }
        #expect(own["tailwind"] == nil && own["gravity"] == 2)
    }
    @Test func roostOnlyRemovesFlyingForCurrentTurnAndDoesNotRewriteConversion() {
        var user = pokemon("Pidgeot"), target = pokemon("Bulbasaur")
        user.hp = 1
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        _ = run(355,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(LocalAdvancedSupportEffects.effectiveTypes(user,conditions:own) == ["normal"])
        LocalAdvancedSupportEffects.endTurn(&own)
        #expect(LocalAdvancedSupportEffects.effectiveTypes(user,conditions:own) == LocalBattleCatalog.types(user))
    }
    @Test func abilityOverridesPersistInBattleConditionsAndSuppressionWinsTrace() throws {
        var user = pokemon("Porygon"), target = pokemon("Bulbasaur")
        let insomnia = try #require(LocalBattleCatalog.abilities.abilities.first { $0.id == 15 })
        var own: [String:Int] = [:], other: [String:Int] = [:], stages: [String:Int] = [:], targetStages: [String:Int] = [:]
        target.status = .sleep
        _ = run(388,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(target.ability?.identifier == insomnia.identifier && target.status == nil)
        _ = run(380,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(LocalAbilityEffects.copiedAbility(target,conditions:other) == nil)
        target.status = .sleep
        _ = run(388,user:&user,target:&target,own:&own,other:&other,stages:&stages,targetStages:&targetStages)
        #expect(other["ability-suppressed"] == 1 && target.ability == nil && target.status == .sleep)
        target.restoreTemporaryBattleForm()
        #expect(target.ability?.identifier != "insomnia")
    }
}
