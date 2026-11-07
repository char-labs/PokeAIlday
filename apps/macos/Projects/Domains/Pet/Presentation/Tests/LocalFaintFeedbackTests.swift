import PetDomain
import Testing
@testable import PetPresentation

struct LocalFaintFeedbackTests {
    @Test func faintFeedbackHidesOnlyDefeatedSideWithoutChangingCommittedHP() {
        let player = GamePokemon(species: "Pikachu"), opponent = GamePokemon(species: "Pidgey")
        let start = LocalFaintFeedback.frame(player: player, opponent: opponent, message: "구구는 쓰러졌다!", isPlayer: false, tick: 0, reducedMotion: false)
        let end = LocalFaintFeedback.frame(player: player, opponent: opponent, message: start.message, isPlayer: false, tick: 30, reducedMotion: false)
        #expect(start.opponentOpacity == 1 && end.opponentOpacity == 0)
        #expect(end.playerOpacity == 1 && end.opponentY == 24)
        #expect(end.player == player && end.opponent == opponent)
        let reduced = LocalFaintFeedback.frame(player: player, opponent: opponent, message: "", isPlayer: true, tick: 0, reducedMotion: true)
        #expect(reduced.playerOpacity == 0 && reduced.opponentOpacity == 1)
    }
}
