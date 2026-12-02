import Foundation
import Testing
@testable import PetDomain

struct LocalEntryTimingTests {
    private func pet(_ species: String, ability: String? = nil) throws -> GamePokemon {
        var value = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        value.refreshLocalStats(random: &random)
        value.ability = nil
        if let ability {
            let data = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == ability })
            value.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: value.serverStats!.dexNumber,
                slot: 1, abilityId: data.id, identifier: ability, displayName: data.displayName, supported: true)
        }
        value.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        return value
    }

    private func game(_ party: [GamePokemon], opponent: GamePokemon? = nil, forced: Bool = false) throws -> TrainerGame {
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        if let opponent {
            var battle = BattleState(wild: opponent, log: "")
            battle.localRandomState = 123
            battle.playerConditions = ["ability-entered": 1]; battle.opponentConditions = ["ability-entered": 1]
            if forced { battle.pendingPlayerSwitch = "faint" }
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func gymStartAnnouncesIntimidateBeforeAnyMoveAndDoesNotRepeatAfterReload() throws {
        let player = try pet("Gyarados", ability: "intimidate")
        var trainer = try game([player])
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.startGym(.boulder), seed: 123) { pages.append($0) }
        #expect(pages.filter { $0.message.contains("위협") }.count == 1)
        #expect(pages.first?.startsBattle == true)
        #expect(trainer.battle?.opponentStages?["attack"] == -1)
        #expect(trainer.active?.moves == player.moves && trainer.active?.hp == player.hp)
        #expect(pages.allSatisfy { $0.move == nil && $0.pokemonTransition == nil })
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(trainer))
        pages.removeAll()
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(!pages.contains { $0.message.contains("위협") })
        #expect(trainer.battle?.opponentStages?["attack"] == -1)
    }

    @Test func forcedSwitchAnnouncesAfterSendOutBeforeNextMoveWithoutSpendingTurn() throws {
        var first = try pet("Bulbasaur"); first.hp = 0
        let next = try pet("Gyarados", ability: "intimidate"), foe = try pet("Rattata")
        var trainer = try game([first, next], opponent: foe, forced: true)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.switchGym(to: next.id)) { pages.append($0) }
        #expect(pages.first?.pokemonTransition?.kind == .sendOut)
        #expect(!pages.contains { $0.startsBattle })
        #expect(pages.dropFirst().contains { $0.message.contains("위협") })
        #expect(trainer.battle?.opponentStages?["attack"] == -1)
        #expect(trainer.battle?.localRandomState == 123)
        #expect(trainer.battle?.wild.moves == foe.moves && trainer.active?.moves == next.moves)
        pages.removeAll()
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(!pages.contains { $0.message.contains("위협") })
    }
    @Test func wildOpponentIntimidatesAtStartWithoutSpendingHPOrRNG() throws {
        let player = try pet("Bulbasaur"), foe = try pet("Gyarados", ability: "intimidate")
        var trainer = try game([player])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(trainer)) as? [String: Any])
        json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: foe, createdAt: Date())))
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.startBattle, seed: 123) { pages.append($0) }
        #expect(pages.count == 1 && pages.first?.startsBattle == true)
        #expect(trainer.battle?.playerStages?["attack"] == -1)
        #expect(trainer.battle?.localRandomState == 123)
        #expect(trainer.active?.hp == player.hp && trainer.battle?.wild.hp == foe.hp)
        #expect(trainer.battle?.wild.moves == foe.moves && trainer.active?.moves == player.moves)
        pages.removeAll()
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(!pages.contains { $0.message.contains("위협") })
    }

    private func wildStart(_ player: GamePokemon, _ foe: GamePokemon) throws -> (TrainerGame, [LocalBattleStep]) {
        var trainer = try game([player])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(trainer)) as? [String: Any])
        json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: foe, createdAt: Date())))
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.startBattle, seed: 123) { pages.append($0) }
        return (trainer, pages)
    }

    /// UpdateStatStage (subscript_0012) plays the stat-down animation on the target before the Intimidate line.
    @Test func intimidatePlaysTheStatDropOnItsTarget() throws {
        let (_, pages) = try wildStart(try pet("Bulbasaur"), try pet("Gyarados", ability: "intimidate"))
        #expect(pages.first?.statChange == LocalBattleStatChange(isPlayer: true, stat: "attack", amount: -1))
    }

    /// TryAbilityOnEntry resolves one kind of ability for every battler, faster first, before the next kind:
    /// a slow Porygon traces Intimidate first, then the faster Tauros intimidates, then Porygon does.
    @Test func entryAbilitiesResolveByKindThenSpeed() throws {
        let (trainer, pages) = try wildStart(try pet("Porygon", ability: "trace"), try pet("Tauros", ability: "intimidate"))
        let lines = pages.map(\.message)
        #expect(lines.count == 3)
        #expect(lines.first?.contains("트레이스") == true)
        #expect(pages.dropFirst().first?.statChange?.isPlayer == true)
        #expect(pages.last?.statChange?.isPlayer == false)
        #expect(trainer.battle?.playerStages?["attack"] == -1 && trainer.battle?.opponentStages?["attack"] == -1)
    }

    /// Hyper Cutter blocks Intimidate through the failed UpdateStatStage branch: a message and no animation.
    @Test func hyperCutterBlocksIntimidateWithAMessage() throws {
        let (trainer, pages) = try wildStart(try pet("Krabby", ability: "hyper-cutter"), try pet("Gyarados", ability: "intimidate"))
        #expect(pages.count == 1 && pages.first?.statChange == nil && pages.first?.message.contains("떨어지지 않는다") == true)
        #expect(trainer.battle?.playerStages?["attack"] ?? 0 == 0)
    }

    /// Mold Breaker (subscript_0177) and Pressure (subscript_0285) announce themselves on entry.
    @Test func moldBreakerAndPressureAnnounceThemselves() throws {
        let (_, pages) = try wildStart(try pet("Pinsir", ability: "mold-breaker"), try pet("Zapdos", ability: "pressure"))
        #expect(pages.map(\.message) == ["쁘사이저는 틀깨기다!", "썬더는 프레셔를 발산하고 있다!"])
    }

    @Test func leavingAndReenteringCanIntimidateAgain() throws {
        let first = try pet("Gyarados", ability: "intimidate"), second = try pet("Bulbasaur"), foe = try pet("Rattata")
        var trainer = try game([first, second], opponent: foe)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.switchGym(to: second.id)) { pages.append($0) }
        #expect(!pages.contains { $0.message.contains("위협") })
        pages.removeAll()
        trainer.performLocalCommand(.switchGym(to: first.id)) { pages.append($0) }
        #expect(pages.filter { $0.message.contains("위협") }.count == 1)
        #expect(pages.firstIndex { $0.pokemonTransition?.kind == .sendOut }! < pages.firstIndex { $0.message.contains("위협") }!)
        #expect(trainer.battle?.opponentStages?["attack"] == -1)
        pages.removeAll()
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(!pages.contains { $0.message.contains("위협") })
    }

    @Test func oldUnmarkedBattleReconcilesBeforeMoveSelectionExactlyOnce() throws {
        let player = try pet("Gyarados", ability: "intimidate")
        var trainer = try game([player], opponent: pet("Rattata"))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(trainer)) as? [String: Any])
        var battle = try #require(json["battle"] as? [String: Any])
        battle.removeValue(forKey: "playerConditions"); battle.removeValue(forKey: "opponentConditions")
        json["battle"] = battle
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.resumeEntry) { pages.append($0) }
        #expect(pages.count == 1 && pages.first?.startsBattle == false)
        #expect(trainer.battle?.opponentStages?["attack"] == -1)
        #expect(trainer.battle?.localRandomState == 123)
        pages.removeAll()
        trainer.performLocalCommand(.resumeEntry) { pages.append($0) }
        #expect(pages.isEmpty)
    }

    @Test func nextGymOpponentAnnouncesAfterItsSendOutBeforeAnotherMove() throws {
        var player = try pet("Bulbasaur"), foe = try pet("Rattata")
        player.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        foe.hp = 1
        var trainer = try game([player], opponent: foe)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(trainer)) as? [String: Any])
        var battle = try #require(trainer.battle)
        battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [try pet("Gyarados", ability: "intimidate")], opponentCount: 2)
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        let send = try #require(pages.firstIndex { $0.pokemonTransition?.kind == .sendOut && $0.pokemonTransition?.isPlayer == false })
        let ability = try #require(pages.firstIndex { $0.message.contains("위협") })
        #expect(send < ability && !pages[ability].startsBattle)
        #expect(trainer.battle?.playerStages?["attack"] == -1)
        pages.removeAll()
        trainer.performLocalCommand(.strike(slot: 0)) { pages.append($0) }
        #expect(!pages.contains { $0.message.contains("위협") })
    }

}
