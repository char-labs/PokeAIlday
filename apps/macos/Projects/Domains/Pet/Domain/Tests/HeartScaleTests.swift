import Foundation
import Testing
@testable import PetDomain

struct HeartScaleTests {
    private func pokemon(_ name: String, hp: Int? = nil) -> GamePokemon {
        var pet = GamePokemon(species: name, level: 5)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        if let hp { pet.hp = hp }
        return pet
    }

    private func wildWin(seed: UInt64) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        let active = pokemon("Bulbasaur")
        var foe = pokemon("Pidgey", hp: 1)
        foe.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = seed
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([active]))
        json["activeID"] = active.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.performLocalCommand(.strike(slot: 0)) { _ in }
        #expect(game.battle == nil)
        return game
    }

    /// App choice (spec 2026-11-26): HGSS has no wild-win drop, so a wild victory borrows the
    /// Rock Smash Heart Scale rate (rock_smash_item.c, 10%).
    @Test func wildVictoryDropsOneHeartScaleAboutOneInTen() throws {
        var drops = 0
        for seed in UInt64(1)...200 {
            let game = try wildWin(seed: seed)
            let count = game.inventory.quantity(of: .heartScale)
            #expect(count <= 1)
            #expect(game.message.hasPrefix("야생 포켓몬과의 배틀에서 승리했다!"))
            #expect(game.message.hasSuffix("\n하트비늘을 손에 넣었다!") == (count == 1))
            drops += count
        }
        #expect((8...35).contains(drops))
    }

    @Test func heartScaleSurvivesTheSaveAndSitsInTheItemsPocket() throws {
        var game = TrainerGame()
        game.inventory.add(.heartScale, count: 3)
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(loaded.inventory.quantity(of: .heartScale) == 3)
        #expect(loaded.inventory.bagItems(in: .items) == [.heartScale])
        #expect(loaded.inventory.fieldBagPockets.contains(.items))
        #expect(InventoryItem.heartScale.displayName == "하트비늘")
    }
}
