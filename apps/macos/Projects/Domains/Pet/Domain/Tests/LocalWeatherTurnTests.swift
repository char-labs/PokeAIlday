import Foundation
import Testing
@testable import PetDomain

struct LocalWeatherTurnTests {
    private func pokemon(_ species: String, move: Int, level: Int = 30) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    private func turns(_ count: Int, player: inout GamePokemon, battle: inout BattleState) -> [LocalBattleStep] {
        var steps: [LocalBattleStep] = []
        for _ in 0..<count { LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) } }
        return steps
    }

    @Test(arguments: [241, 201, 240]) func replacingMountSilverHailClearsItUntilTheNextBattle(move: Int) throws {
        let weather = [241: ("sun", "heat-rock"), 201: ("sandstorm", "smooth-rock"), 240: ("rain", "damp-rock")][move]!
        for useRock in [false, true] {
            var player = try pokemon("Onix", move: move)
            player.heldItem = useRock ? weather.1 : nil
            var battle = BattleState(wild: try pokemon("Sandslash", move: 150), log: "")
            battle.weather = .mountSilverHail
            battle.localRandomState = 7
            _ = turns(1, player: &player, battle: &battle)
            let remaining = useRock ? 7 : 4
            #expect(battle.weather == .init(kind: weather.0, remainingTurns: remaining))
            #expect(battle.weather?.isVisible == true)
            battle = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
            player.moves = battle.wild.moves
            let steps = turns(remaining + 1, player: &player, battle: &battle)
            #expect(steps.filter { $0.weather?.phase == .ends }.count == 1)
            #expect(battle.weather == nil)
        }
    }

    @Test func usingHailInMountSilverHailPreservesPermanentWeatherEvenUnderCloudNine() throws {
        var player = try pokemon("Seel", move: 258)
        var opponent = try pokemon("Psyduck", move: 150)
        var random = LocalBattleRandom(state: 1)
        opponent.ability = nil
        opponent.refreshLocalStats(random: &random, initialAbilitySlot: 2)
        #expect(opponent.ability?.identifier == "cloud-nine")
        var battle = BattleState(wild: opponent, log: "")
        battle.weather = .mountSilverHail
        battle.localRandomState = 1
        _ = turns(1, player: &player, battle: &battle)
        #expect(battle.weather == .mountSilverHail)
    }

    @Test func hailLastsFiveTurnsWithFourResidualHitsAndAnEndPage() throws {
        var player = try pokemon("Bulbasaur", move: 258)
        var battle = BattleState(wild: try pokemon("Magikarp", move: 150), log: "")
        battle.localRandomState = 1
        var steps = turns(1, player: &player, battle: &battle)
        #expect(steps.contains { $0.message == "싸라기눈이 내리기 시작했다!" })
        player.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        steps += turns(4, player: &player, battle: &battle)
        #expect(steps.filter { $0.weather?.phase == .continues }.count == 4)
        #expect(steps.filter { $0.weather?.phase == .ends }.map(\.message) == ["싸라기눈이 그쳤다!"])
        let hits = steps.filter { if case .damage = $0.weather?.phase { return true } else { return false } }
        #expect(hits.count == 8)
        #expect(hits.contains { $0.message == "싸라기눈이 이상해씨를 덮쳤다!" })
        for hit in hits {
            let playerHurt = hit.weather?.phase == .damage(isPlayer: true)
            #expect(playerHurt ? hit.initialPlayerHP! > hit.player.hp : hit.initialOpponentHP! > hit.opponent.hp)
        }
        #expect(steps.last?.weather?.phase == .ends)
        #expect(battle.weather == nil)
        #expect(player.hp == player.maxHP - 4 * max(1, player.maxHP / 16))
    }

    @Test func weatherResolvesBeforePoisonAndFollowsSpeedOrder() throws {
        var player = try pokemon("Bulbasaur", move: 150)
        player.status = .poison
        var battle = BattleState(wild: try pokemon("Jolteon", move: 150, level: 60), log: "")
        battle.localRandomState = 1
        battle.weather = .init(kind: "hail", remainingTurns: 3)
        let messages = turns(1, player: &player, battle: &battle).map(\.message)
        let continues = try #require(messages.firstIndex(of: "싸라기눈이 내리고 있다!"))
        let opponentHit = try #require(messages.firstIndex(of: "싸라기눈이 쥬피썬더를 덮쳤다!"))
        let playerHit = try #require(messages.firstIndex(of: "싸라기눈이 이상해씨를 덮쳤다!"))
        let poison = try #require(messages.firstIndex(of: "이상해씨는 독에 의해 데미지를 입었다!"))
        #expect(continues < opponentHit && opponentHit < playerHit && playerHit < poison)
        #expect(battle.weather?.remainingTurns == 2)
    }

    /// HGSS `BattleControllerPlayer_UpdateFieldCondition` runs `TryFaintMon` (and the battle-over check) before weather.
    @Test(arguments: [0, 1]) func knockedOutLastPokemonEndsTheBattleBeforeHail(replacements: Int) throws {
        var player = try pokemon("Bulbasaur", move: 150, level: 5)
        player.hp = 1
        var battle = BattleState(wild: try pokemon("Jolteon", move: 33, level: 60), log: "")
        battle.localRandomState = 1
        battle.weather = .mountSilverHail
        battle.playerConditions = ["replacement-count": replacements]
        let opponentHP = battle.wild.hp
        let steps = turns(1, player: &player, battle: &battle)
        #expect(player.hp == 0)
        #expect(steps.contains { $0.weather?.phase == .continues } == (replacements > 0))
        #expect(replacements > 0 || battle.wild.hp == opponentHP)
    }

    @Test func cloudNineKeepsTheContinuePageWithoutEffects() throws {
        var player = GamePokemon(species: "Bulbasaur", level: 30), opponent = GamePokemon(species: "Psyduck", level: 30)
        let ability = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "cloud-nine" })
        opponent.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 54, slot: 2, abilityId: ability.id,
            identifier: "cloud-nine", displayName: ability.displayName, supported: true)
        var weather: BattleWeatherState? = .init(kind: "sandstorm", remainingTurns: 4)
        var logs: [String] = [], steps: [LocalBattleStep] = []
        LocalMoveEffects.weatherResidual(player: &player, opponent: &opponent, weather: &weather, gymID: nil, logs: &logs) { steps.append($0) }
        #expect(steps.map(\.message) == ["모래바람이 불고 있다!"])
        #expect(steps.first?.weather == .init(kind: "sandstorm", phase: .continues))
        #expect(weather?.remainingTurns == 3)
    }

    @Test(arguments: [true, false]) func drySkinRainHealGetsAHealPageWithItsHP(isPlayer: Bool) throws {
        var player = GamePokemon(species: "Parasect", level: 30), opponent = GamePokemon(species: "Parasect", level: 30)
        let ability = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "dry-skin" })
        var healer = isPlayer ? player : opponent
        healer.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 47, slot: 2, abilityId: ability.id,
            identifier: "dry-skin", displayName: ability.displayName, supported: true)
        healer.hp -= 20
        if isPlayer { player = healer } else { opponent = healer }
        var weather: BattleWeatherState? = .init(kind: "rain", remainingTurns: 4)
        var logs: [String] = [], steps: [LocalBattleStep] = []
        LocalMoveEffects.weatherResidual(player: &player, opponent: &opponent, weather: &weather, gymID: nil, logs: &logs) { steps.append($0) }
        let heal = try #require(steps.first { $0.weather?.healsHP == true })
        #expect(heal.weather == .init(kind: "rain", phase: .heal(isPlayer: isPlayer)))
        let before = isPlayer ? heal.initialPlayerHP : heal.initialOpponentHP
        let after = isPlayer ? heal.player.hp : heal.opponent.hp
        #expect(before == healer.hp && after == healer.hp + max(1, healer.maxHP / 8))
    }

    @Test func dialogueCoversEachWeather() {
        #expect(["rain", "sun", "sandstorm", "hail"].map(WeatherDialogue.starts) ==
            ["비가 내리기 시작했다!", "햇살이 강해졌다!", "모래바람이 불기 시작했다!", "싸라기눈이 내리기 시작했다!"])
        #expect(["rain", "sun", "sandstorm", "hail"].map(WeatherDialogue.ends) ==
            ["비가 그쳤다!", "햇살이 약해졌다!", "모래바람이 가라앉았다!", "싸라기눈이 그쳤다!"])
        #expect(LocalBattleWeatherFeedback(kind: "sun", phase: .continues).battleAnimationID == 22)
        #expect(LocalBattleWeatherFeedback(kind: "fog", phase: .continues).battleAnimationID == nil)
    }
}
