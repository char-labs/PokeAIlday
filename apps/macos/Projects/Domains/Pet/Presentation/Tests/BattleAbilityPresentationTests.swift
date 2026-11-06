import Foundation
import PetDomain
import Testing
@testable import PetPresentation

struct BattleAbilityPresentationTests {
    @Test func abilityReceiptPreservesMetadataAndUsesOnlyServerHP() throws {
        let player = GamePokemon(species: "Pikachu", level: 25)
        let opponent = GamePokemon(species: "Jolteon", level: 25)
        let event = BattleVisualEvent(kind: "ability", side: "opponent", hpBefore: 10,
            hpAfter: 20, maxHP: opponent.maxHP, abilityId: 10, abilityName: "축전", abilityAction: "HEAL")
        let presentation = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [event])
        let restored = try JSONDecoder().decode(BattlePresentation.self, from: JSONEncoder().encode(presentation))
        #expect(restored.isPlayable)
        #expect(restored.events[0].abilityId == 10)
        let timeline = BattleTimeline(restored, catalog: nil, reducedMotion: true)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == 20)
        for tick in 0...timeline.totalFrames {
            #expect(timeline.frame(at: tick).effect.isEmpty)
            #expect(timeline.frame(at: tick).player.hp == player.hp)
        }
    }

    @Test func missingAbilityMetadataRejectsReceipt() {
        let pokemon = GamePokemon(species: "Gengar", level: 25)
        let presentation = BattlePresentation(id: UUID(), player: pokemon, opponent: pokemon, events: [
            .init(kind: "ability", side: "opponent", hpBefore: 10, hpAfter: 10, maxHP: 30),
        ])
        #expect(!presentation.isPlayable)
    }
}
