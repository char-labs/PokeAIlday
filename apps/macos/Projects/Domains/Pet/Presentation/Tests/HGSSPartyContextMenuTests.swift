import Testing
@testable import PetPresentation

struct HGSSPartyContextMenuTests {
    @Test func leadEntryAppearsOnlyForAHealthyNonLeadOutsideBattle() {
        typealias Menu = HGSSPartyContextMenu
        #expect(Menu.options(inBattle: false, isLocalOnly: true, canLead: true) == [.summary, .lead, .swap, .nickname, .quit])
        // The current lead or a fainted Pokémon: no lead entry.
        #expect(Menu.options(inBattle: false, isLocalOnly: true, canLead: false) == [.summary, .swap, .nickname, .quit])
        #expect(Menu.options(inBattle: false, isLocalOnly: false, canLead: true) == [.summary, .lead, .swap, .quit])
        #expect(Menu.options(inBattle: true, isLocalOnly: true, canLead: true) == [.summary, .quit])
    }
}
