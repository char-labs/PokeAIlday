import PetDomain
import Testing
@testable import PetPresentation

struct MoveLearningReceiptTests {
    private let tackle = GameMove(name: "Tackle", power: 40, pp: 35, maxPP: 35, moveId: 33)
    private let vine = GameMove(name: "Vine Whip", power: 35, pp: 15, maxPP: 15, moveId: 22)
    @Test func failedOrUnchangedDecisionCannotAnnounceSuccess() {
        #expect(MoveLearningReceipt.messages(pokemon: "이상해씨", previous: [tackle], current: [tackle]).isEmpty)
    }
    @Test func replacementHasSeparateForgetAndLearnPages() {
        let pages = MoveLearningReceipt.messages(pokemon: "이상해씨", previous: [tackle], current: [vine])
        #expect(pages.count == 4)
        #expect(pages[1].contains("몸통박치기"))
        #expect(pages[3].contains("덩굴채찍"))
    }
    @Test func newSlotOnlyAnnouncesTheCommittedNewMove() {
        let pages = MoveLearningReceipt.messages(pokemon: "이상해씨", previous: [tackle], current: [tackle, vine])
        #expect(pages.count == 1 && pages[0].contains("덩굴채찍"))
    }
}
