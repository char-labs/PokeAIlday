import PetDomain
import Testing
@testable import PetPresentation

struct BattleExperienceExitTests {
    private func awardStep() -> LocalBattleStep {
        let actor = GamePokemon(species: "Bulbasaur", level: 20)
        let recipient = GamePokemon(species: "Squirtle", level: 7)
        var opponent = GamePokemon(species: "Rattata", level: 15); opponent.hp = 0
        return LocalBattleStep(player: actor, opponent: opponent, message: "경험치를 얻었다!",
            experienceAward: .init(pokemonID: recipient.id, rawExperience: 100, initialNormalizedExperience: 590,
                finalNormalizedExperience: 720, initialLevel: 5, finalLevel: 7), experienceRecipient: recipient)
    }
    @Test func crossedRailsReachFullBeforeResetAndKeepLevelUntilReset() {
        let timeline = BattleExperienceTimeline(initial: 590, final: 720)
        let fullFrames = (0..<timeline.duration).filter { timeline.fraction(at: $0) == 1 }
        #expect(fullFrames.count == 24)
        let first = fullFrames.first!
        #expect(timeline.level(initialLevel: 5, finalLevel: 7, at: first) == 5)
        #expect(timeline.fraction(at: first + 12) == 0)
        #expect(timeline.level(initialLevel: 5, finalLevel: 7, at: first + 12) == 6)
        #expect(timeline.level(initialLevel: 5, finalLevel: 7, at: timeline.duration) == 7)
        #expect(timeline.fraction(at: timeline.duration) == 0.2)
    }
    @Test func benchedRecipientGetsOnlyTheMessageWhileTheFieldHUDStaysPut() {
        // HGSS Task_GetExp animates the gauge only when the recipient is the active battler.
        let step = awardStep()
        #expect(LocalBattleExperiencePresentation.isBenched(step))
        for completed in [false, true] {
            let frame = LocalBattleDialoguePresentation.frame(step: step, completed: completed, pendingFaints: [], reducedMotion: false)
            #expect(frame.player.id == step.player.id)
            #expect(frame.playerHUDPokemon?.id == step.player.id)
            #expect(frame.playerExperienceFraction == nil && frame.playerLevelOverride == nil)
            #expect(frame.message == step.message)
        }
    }

    @Test func capturedOpponentAndHUDStayHiddenOnGrowthPages() {
        let sample = awardStep()
        var caught = sample.opponent
        caught.hp = 1
        for award in [sample.experienceAward, nil] {
            let step = LocalBattleStep(player: sample.player, opponent: caught, message: sample.message,
                experienceAward: award, opponentCaptured: true, experienceRecipient: sample.experienceRecipient)
            for completed in [false, true] {
                let frame = LocalBattleDialoguePresentation.frame(step: step, completed: completed, pendingFaints: [], reducedMotion: false)
                #expect(frame.opponentOpacity == 0 && frame.opponentHUDX == -256)
                #expect(frame.opponent.hp == 1)
            }
        }
    }

    @Test func fieldRecipientAnimatesItsOwnEXPBarAndSettlesCorrectly() {
        let benched = awardStep()
        let fieldStep = LocalBattleStep(player: benched.player, opponent: benched.opponent, message: benched.message,
            experienceAward: .init(pokemonID: benched.player.id, rawExperience: 100, initialNormalizedExperience: 590,
                finalNormalizedExperience: 720, initialLevel: 5, finalLevel: 7), experienceRecipient: benched.player)
        #expect(!LocalBattleExperiencePresentation.isBenched(fieldStep))
        let start = LocalBattleDialoguePresentation.frame(step: fieldStep, completed: false, pendingFaints: [], reducedMotion: false)
        let end = LocalBattleDialoguePresentation.frame(step: fieldStep, completed: true, pendingFaints: [], reducedMotion: false)
        #expect(start.playerHUDPokemon?.id == fieldStep.player.id)
        #expect(start.playerExperienceFraction == 0.9 && start.playerLevelOverride == 5)
        #expect(end.playerExperienceFraction == 0.2 && end.playerLevelOverride == 7)
        #expect(end.opponentOpacity == 0 && end.opponentHUDX == -256)
        let reduced = LocalBattleDialoguePresentation.frame(step: fieldStep, completed: false, pendingFaints: [], reducedMotion: true)
        #expect(reduced.playerExperienceFraction == end.playerExperienceFraction)
    }

    @Test func levelUpPageShowsItsAnnouncedLevelInsteadOfTheFinalMultiLevelResult() {
        let award = awardStep()
        let page = LocalBattleStep(player: award.player, opponent: award.opponent, message: "레벨 6이 되었다!",
            experienceRecipient: award.player, experienceDisplayLevel: 6)
        let frame = LocalBattleDialoguePresentation.frame(step: page, completed: true, pendingFaints: [], reducedMotion: false)
        #expect(frame.playerLevelOverride == 6 && frame.player.id == award.player.id)
        let benchedPage = LocalBattleStep(player: award.player, opponent: award.opponent, message: "레벨 6이 되었다!",
            experienceRecipient: award.experienceRecipient, experienceDisplayLevel: 6)
        let benchedFrame = LocalBattleDialoguePresentation.frame(step: benchedPage, completed: true, pendingFaints: [], reducedMotion: false)
        #expect(benchedFrame.playerLevelOverride == nil && benchedFrame.playerHUDPokemon == nil)
    }
    @Test func exitFadesMonotonicallyAndEndsBlackIncludingReducedMotion() {
        let award = awardStep()
        let step = LocalBattleStep(player: award.player, opponent: award.opponent, message: "승리했다!", fadesBattleOut: true)
        var caught = award.opponent; caught.hp = 1
        let captureExit = LocalBattleStep(player: award.player, opponent: caught, message: "잡았다!", opponentCaptured: true, fadesBattleOut: true)
        #expect(LocalBattleExitTimeline().frame(step: captureExit, at: 0).opponentOpacity == 0)
        for reduced in [false, true] {
            let timeline = LocalBattleExitTimeline(reducedMotion: reduced)
            let frames = (0...timeline.duration).map { timeline.frame(step: step, at: $0) }
            #expect(frames.first?.battleExitOpacity == 0 && frames.last?.battleExitOpacity == 1)
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.battleExitOpacity <= $1.battleExitOpacity })
            #expect(frames.allSatisfy { $0.opponentOpacity == 0 })
        }
    }
}
