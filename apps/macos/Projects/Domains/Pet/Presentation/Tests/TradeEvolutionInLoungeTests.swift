import PetDomain
import Testing
@testable import PetPresentation

/// A traded Pokémon evolves right after the trade, as in HGSS. The trade screen now closes back to the Lounge, not
/// the menu, so the Lounge has to let that evolution play.
struct TradeEvolutionInLoungeTests {
    private let byTrade = PendingEvolution(sourceSpeciesName: "Kadabra", targetSpeciesName: "Alakazam", level: 1)
    private let byLevel = PendingEvolution(sourceSpeciesName: "Abra", targetSpeciesName: "Kadabra", level: 16)

    @Test func aTradeEvolutionPlaysInTheLoungeTheTradeClosedTo() {
        #expect(PopoverDestination.evolutionCanPlay(showsMainMenu: false, destination: .lounge, evolution: byTrade))
    }

    /// Other evolutions wait for the menu as before, so none cuts into a Lounge conversation.
    @Test func aLevelEvolutionStillWaitsForTheMenu() {
        #expect(!PopoverDestination.evolutionCanPlay(showsMainMenu: false, destination: .lounge, evolution: byLevel))
        #expect(PopoverDestination.evolutionCanPlay(showsMainMenu: true, destination: .lounge, evolution: byLevel))
        #expect(!PopoverDestination.evolutionCanPlay(showsMainMenu: false, destination: .party, evolution: byTrade))
    }
}
