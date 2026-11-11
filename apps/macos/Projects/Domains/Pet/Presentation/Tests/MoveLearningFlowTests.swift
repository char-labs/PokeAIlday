import CoreGraphics
import Testing
@testable import PetPresentation

struct MoveLearningFlowTests {
    @Test func dialogueAndAnswersLeaveTheExistingScreenVisible() {
        #expect(MoveLearningLayout.dialog == CGRect(x: 0, y: 288, width: 512, height: 96))
        #expect(MoveLearningLayout.answers.maxY < MoveLearningLayout.dialog.minY)
        #expect(MoveLearningLayout.answers.maxX <= MoveLearningLayout.canvas.width)
    }
    @Test func replacementRowsFollowOriginalMoveLearningMap18() {
        // Original DS move page: four32px rows from y8, new move at y152.
        #expect(MoveLearningLayout.row(0) == CGRect(x: 8, y: 16, width: 248, height: 64))
        #expect(MoveLearningLayout.row(4).maxY == 368)
        let canvas = CGRect(origin: .zero, size: MoveLearningLayout.canvas)
        for slot in 0..<5 { #expect(canvas.contains(MoveLearningLayout.row(slot))) }
        #expect(!MoveLearningLayout.details.intersects(MoveLearningLayout.row(0)))
        #expect(canvas.contains(MoveLearningLayout.details))
        #expect(canvas.contains(MoveLearningLayout.back))
        #expect(!MoveLearningLayout.details.intersects(MoveLearningLayout.back))
    }

    @Test func fullMovesUseSeparateDialoguePagesBeforeReplacement() {
        var flow = MoveLearningFlow()
        #expect(flow.handle(.confirm, moveCount: 4) == nil)
        #expect(flow.phase == .capacity)
        #expect(flow.handle(.confirm, moveCount: 4) == nil)
        #expect(flow.phase == .offer)
        #expect(flow.handle(.up, moveCount: 4) == nil)
        #expect(flow.handle(.confirm, moveCount: 4) == nil)
        #expect(flow.phase == .replacement)
    }
    @Test func replacementListUsesAllDirectionsAndRequiresExplicitConfirmation() {
        var flow = MoveLearningFlow(phase: .replacement)
        _ = flow.handle(.left, moveCount: 4)
        #expect(flow.selectedSlot == 4)
        _ = flow.handle(.right, moveCount: 4)
        #expect(flow.selectedSlot == 0)
        _ = flow.handle(.number(3), moveCount: 4)
        #expect(flow.selectedSlot == 2)
        #expect(flow.handle(.confirm, moveCount: 4) == nil)
        #expect(flow.phase == .confirmForget(2))
        #expect(flow.selectsYes == false)
        _ = flow.handle(.left, moveCount: 4)
        #expect(flow.handle(.confirm, moveCount: 4) == .learn(2))
    }
    @Test func cancelPreservesPendingMoveAndDoesNotDiscardIt() {
        var flow = MoveLearningFlow()
        #expect(flow.handle(.cancel, moveCount: 4) == .later)
        flow.phase = .replacement
        #expect(flow.handle(.cancel, moveCount: 4) == nil)
        #expect(flow.phase == .offer)
        flow.phase = .confirmForget(1)
        #expect(flow.handle(.back, moveCount: 4) == nil)
        #expect(flow.phase == .replacement)
    }
    @Test func giveUpAndEmptySlotUseExistingCallbackSlotContract() {
        var flow = MoveLearningFlow(phase: .offer)
        #expect(flow.answer(true, moveCount: 3) == .learn(3))
        flow.phase = .offer
        #expect(flow.answer(false, moveCount: 4) == nil)
        #expect(flow.phase == .confirmGiveUp)
        #expect(flow.answer(true, moveCount: 4) == .learn(-1))
        flow.phase = .confirmGiveUp
        #expect(flow.answer(false, moveCount: 4) == nil)
        #expect(flow.phase == .offer)
    }
    @Test func submittedYesDoesNotJumpBackToNoBeforeCommittedResult() {
        for phase in [MoveLearningFlow.Phase.offer, .confirmForget(2), .confirmGiveUp] {
            var flow = MoveLearningFlow(phase: phase)
            let count = phase == .offer ? 3 : 4
            let action = flow.answer(true, moveCount: count)
            #expect(action != nil)
            #expect(flow.selectsYes)
            #expect(flow.phase == phase)
        }
    }

    @Test func busyDecisionConsumesAllInputsWithoutChangingSelectionOrSendingAgain() {
        var flow = MoveLearningFlow(phase: .confirmForget(1), selectsYes: true)
        let before = flow
        for key in [GameKey.confirm, .cancel, .back, .down, .right, .number(2)] {
            #expect(flow.handle(key, moveCount: 4, busy: true) == nil)
            #expect(flow.phase == before.phase && flow.selectsYes == before.selectsYes)
        }
        #expect(flow.answer(false, moveCount: 4, busy: true) == nil)
        #expect(flow.selectsYes)
        #expect(flow.handle(.confirm, moveCount: 4) == .learn(1))
        #expect(flow.selectsYes)
    }

    @Test func newQuestionDefaultsToNoAndDeclineDoesNotCommitAReplacement() {
        var flow = MoveLearningFlow(phase: .offer)
        #expect(flow.answer(true, moveCount: 4) == nil)
        #expect(flow.phase == .replacement && !flow.selectsYes)
        _ = flow.handle(.confirm, moveCount: 4)
        #expect(flow.phase == .confirmForget(0) && !flow.selectsYes)
        #expect(flow.answer(false, moveCount: 4) == nil)
        #expect(flow.phase == .replacement)
        flow.selectedSlot = 4
        _ = flow.handle(.confirm, moveCount: 4)
        #expect(flow.phase == .confirmGiveUp && !flow.selectsYes)
        #expect(flow.handle(.cancel, moveCount: 4) == nil)
        #expect(flow.phase == .replacement)
    }

}
