import Testing
@testable import PetPresentation

struct BattleMoveLearningFlowTests {
    @Test func battleReplacementCommitsWithoutAnExtraConfirmation() {
        var flow = MoveLearningFlow(inBattle: true, phase: .replacement)
        _ = flow.handle(.number(3), moveCount: 4)
        #expect(flow.handle(.confirm, moveCount: 4) == .learn(2))
    }
    @Test func cancelAlwaysAsksBeforeGivingUpAndNoRestartsTheOriginalInvitation() {
        for phase in [MoveLearningFlow.Phase.offer, .replacement] {
            var flow = MoveLearningFlow(inBattle: true, phase: phase)
            #expect(flow.handle(.cancel, moveCount: 4) == nil)
            #expect(flow.phase == .cancelled)
            _ = flow.handle(.confirm, moveCount: 4)
            #expect(flow.phase == .confirmGiveUp)
            #expect(flow.answer(false, moveCount: 4) == nil)
            #expect(flow.phase == .invitation)
            _ = flow.handle(.cancel, moveCount: 4)
            #expect(flow.phase == .capacity)
        }
    }
    @Test func selectingTheNewMoveDoesNotForgetAnExistingSlot() {
        var flow = MoveLearningFlow(inBattle: true, phase: .replacement, selectedSlot: 4)
        #expect(flow.handle(.confirm, moveCount: 4) == nil)
        #expect(flow.phase == .cancelled)
        _ = flow.handle(.confirm, moveCount: 4)
        #expect(flow.answer(true, moveCount: 4) == .learn(-1))
    }
}
