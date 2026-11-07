import Foundation
import Testing
@testable import PetDomain

struct TrainerGameKoreanTextTests {
    @Test func wildBattleIntroductionUsesTheDisplayedNameParticle() throws {
        for (species, message) in [("Pidgey", "야생 구구가 나타났다!"), ("Charizard", "야생 리자몽이 나타났다!"), ("Nidoran♀", "야생 니드런♀이 나타났다!")] {
            var game = TrainerGame()
            game.chooseStarter("Bulbasaur")
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
            json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: GamePokemon(species: species, level: 5), createdAt: Date())))
            game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            game.performLocalCommand("startBattle", seed: 1)
            #expect(game.message == message)
            #expect(game.battle?.log == message)
        }
    }

    @Test func purchaseUsesTheItemParticle() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        game.performLocalCommand("purchase", item: InventoryItem.ether.rawValue)
        #expect(game.message == "PP에이드를 구입했습니다.")
        game.performLocalCommand("purchase", item: InventoryItem.potion.rawValue)
        #expect(game.message == "상처약을 구입했습니다.")
    }

    @Test func gymIntroductionUsesTheLeaderParticle() {
        let names = ["웅과", "이슬과", "마티스와", "민화와", "독수와", "초련과", "강연과", "비주기와"]
        for (index, badge) in GymBadge.allCases.enumerated() {
            var game = TrainerGame()
            game.chooseStarter("Bulbasaur")
            for previous in GymBadge.allCases.prefix(index) {
                _ = game.applyGymBattleResult(.init(badge: previous, outcome: .victory))
            }
            game.performLocalCommand("startGym", item: badge.rawValue, seed: 1)
            #expect(game.message == "\(names[index])의 배틀 시작!")
        }
    }

    @Test func rosterReleaseLocalizesNameAndSelectsObjectParticle() throws {
        let roster = ["Pidgey", "Charizard", "Bulbasaur", "Squirtle", "Pikachu", "Mew", "Abra"].map { GamePokemon(species: $0) }
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(roster))
        json["activeID"] = roster[0].id.uuidString
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.resolveRosterRelease(releasing: roster[0].id)
        #expect(game.message == "구구를 놓아주었다.")
        json["activeID"] = roster[1].id.uuidString
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.resolveRosterRelease(releasing: roster[1].id)
        #expect(game.message == "리자몽을 놓아주었다.")
    }
}
