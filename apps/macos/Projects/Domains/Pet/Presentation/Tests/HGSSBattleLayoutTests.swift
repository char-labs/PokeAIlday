import Foundation
import PetDomain
import Testing
@testable import PetPresentation

struct HGSSBattleLayoutTests {
    @Test func upperDisplayIsOneDSScreenWithFortyEightPixelMessageArea() {
        #expect(HGSSBattleLayout.canvas == CGSize(width: 512, height: 384))
        #expect(HGSSBattleLayout.stage == CGRect(x: 0, y: 0, width: 512, height: 288))
        #expect(HGSSBattleLayout.message == CGRect(x: 0, y: 288, width: 512, height: 96))
        #expect(HGSSBattleLayout.stage.maxY == HGSSBattleLayout.message.minY)
        #expect(HGSSBattleLayout.message.maxY == HGSSBattleLayout.canvas.height)
        #expect(HGSSBattleLayout.opponentHUD.minX == 0)
        #expect(HGSSBattleLayout.playerHUD.minX == 256)
        #expect(HGSSBattleLayout.playerHUD.maxY == HGSSBattleLayout.stage.maxY)
        for rect in [HGSSBattleLayout.stage, HGSSBattleLayout.message, HGSSBattleLayout.playerHUD, HGSSBattleLayout.opponentHUD] {
            for edge in [rect.minX, rect.minY, rect.width, rect.height] {
                #expect(edge.truncatingRemainder(dividingBy: 2) == 0)
            }
        }
    }

    @Test func healthThresholdsAndMinimumVisiblePixelMatchBattlePresentation() {
        #expect(HGSSBattleHUDMetrics.healthTier(current: 51, maximum: 100) == .green)
        #expect(HGSSBattleHUDMetrics.healthTier(current: 50, maximum: 100) == .yellow)
        #expect(HGSSBattleHUDMetrics.healthTier(current: 21, maximum: 100) == .yellow)
        #expect(HGSSBattleHUDMetrics.healthTier(current: 20, maximum: 100) == .red)
        #expect(HGSSBattleHUDMetrics.healthTier(current: 0, maximum: 0) == .red)
        #expect(HGSSBattleHUDMetrics.healthPixels(current: 1, maximum: 999) == 1)
        #expect(HGSSBattleHUDMetrics.healthPixels(current: 100, maximum: 100) == 48)
        #expect(HGSSBattleHUDMetrics.healthPixels(current: 200, maximum: 100) == 48)
        #expect(HGSSBattleHUDMetrics.healthPixels(current: 0, maximum: 100) == 0)
    }

    @Test func experienceHandlesBoundariesPendingEvolutionAndMaximumLevel() {
        var pokemon = GamePokemon(species: "Bulbasaur", level: 5)
        #expect(HGSSBattleHUDMetrics.experiencePixels(pokemon) == 0)
        pokemon.progression = PetProgression(profile: PetProfile(speciesName: "Bulbasaur", level: 5, experience: 550))
        #expect(HGSSBattleHUDMetrics.experiencePixels(pokemon) == 48)
        pokemon.progression = PetProgression(profile: PetProfile(speciesName: "Bulbasaur", level: 5, experience: 600))
        #expect(HGSSBattleHUDMetrics.experiencePixels(pokemon) == 96)
        pokemon.progression = PetProgression(profile: PetProfile(speciesName: "Bulbasaur", level: 15, experience: 1500))
        pokemon.progression.enqueueLevelUps(through: 16)
        _ = pokemon.progression.advanceUntilDecision()
        #expect(pokemon.progression.pendingEvolution != nil)
        #expect(HGSSBattleHUDMetrics.experiencePixels(pokemon) == 96)
        pokemon.progression = PetProgression(profile: PetProfile(speciesName: "Venusaur", level: 100, experience: 10000))
        #expect(HGSSBattleHUDMetrics.experiencePixels(pokemon) == 0)
    }
    @Test func battleExperienceRemainsVisibleWhileEvolutionWaits() {
        var pokemon = GamePokemon(species: "Bulbasaur", level: 15)
        pokemon.progression.enqueueLevelUps(through: 16)
        _ = pokemon.progression.advanceUntilDecision()
        _ = pokemon.grantBattleExperience(amount: 100)
        #expect(pokemon.progression.pendingEvolution != nil)
        let expected = min(1, max(0, Double(pokemon.progression.profile.experience - pokemon.progression.profile.level * 100) / 100))
        #expect(HGSSBattleHUDMetrics.experienceFraction(pokemon) == expected)
        #expect(expected < 1)
    }

}
