import Foundation
import Testing
@testable import PetPresentation

struct PartySummaryKeyboardTests {
    private let ids = [UUID(), UUID(), UUID()]

    @Test func upOnTheMovesPageMovesTheMoveCursorEvenForTheFirstPokemon() {
        let step = PartyPokemonSummaryView.verticalStep(.up, page: .moves, partyIDs: ids, current: ids[0],
                                                        moveCursor: 3, moveCount: 4)
        #expect(step == .moveCursor(2))
    }

    @Test func downOnTheLastMoveReachesTheButtonRow() {
        #expect(PartyPokemonSummaryView.verticalStep(.down, page: .moves, partyIDs: ids, current: ids[1],
                                                     moveCursor: 3, moveCount: 4) == .footer)
    }

    @Test func otherPagesWalkTheParty() {
        #expect(PartyPokemonSummaryView.verticalStep(.up, page: .condition, partyIDs: ids, current: ids[1],
                                                     moveCursor: 0, moveCount: 4) == .pokemon(ids[0]))
        #expect(PartyPokemonSummaryView.verticalStep(.down, page: .condition, partyIDs: ids, current: ids[2],
                                                     moveCursor: 0, moveCount: 4) == .footer)
        #expect(PartyPokemonSummaryView.verticalStep(.up, page: .condition, partyIDs: ids, current: ids[0],
                                                     moveCursor: 0, moveCount: 4) == PartyPokemonSummaryView.VerticalStep.none)
    }
}
