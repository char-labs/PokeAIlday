import PetDomain
import Testing
@testable import PetPresentation

struct AnalyticsBattlePhaseTests {
    private let player = GamePokemon(species: "Bulbasaur", level: 5)
    private let opponent = GamePokemon(species: "Rattata", level: 3)

    @Test func switchPagesAreToldApart() {
        for (kind, phase) in [(LocalPokemonTransition.Kind.recall, AnalyticsBattlePhase.recall), (.sendOut, .sendOut), (.forcedExit, .forcedExit)] {
            let step = LocalBattleStep(player: player, opponent: opponent, message: "",
                                       pokemonTransition: LocalPokemonTransition(kind: kind, isPlayer: true))
            #expect(AnalyticsBattlePhase(step: step) == phase)
        }
    }

    @Test func otherPagesFollowThePlaybackOrder() {
        let hit = LocalBattleStep(player: player, opponent: opponent, message: "")
        #expect(AnalyticsBattlePhase(step: hit) == .move)
        #expect(AnalyticsBattlePhase(step: LocalBattleStep(player: player, opponent: opponent, message: "",
                                                          faintedSideIsPlayer: true, hitSteps: [hit])) == .move)
        #expect(AnalyticsBattlePhase(step: LocalBattleStep(player: player, opponent: opponent, message: "",
                                                          faintedSideIsPlayer: true)) == .faint)
        #expect(AnalyticsBattlePhase(step: LocalBattleStep(player: player, opponent: opponent, message: "",
                                                          fadesBattleOut: true)) == .battleExit)
        #expect(AnalyticsBattlePhase(step: LocalBattleStep(player: player, opponent: opponent, message: "",
                                                          trainerAppearance: .leaving)) == .trainer)
    }

    @Test func aCoveredPanelIsNotVisible() {
        #expect(AnalyticsPanelVisibility(isOpen: true, isUncovered: true) == .visible)
        #expect(AnalyticsPanelVisibility(isOpen: true, isUncovered: false) == .covered)
        #expect(AnalyticsPanelVisibility(isOpen: false, isUncovered: false) == .closed)
    }
}
