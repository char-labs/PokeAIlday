import Foundation
import Testing
@testable import PetDomain

struct HeldItemTests {
    private func local(_ stacks: [InventoryItem: Int] = [:], holding: String? = nil) -> (game: TrainerGame, id: UUID) {
        var game = TrainerGame()
        var pet = GamePokemon(species: "Bulbasaur", level: 20)
        var random = LocalBattleRandom(state: 42)
        pet.refreshLocalStats(random: &random)
        pet.heldItem = holding
        game.pokemon = [pet]
        game.activeID = pet.id
        game.inventory = Inventory(stacks: stacks)
        return (game, pet.id)
    }

    /// Trades reject a held item the catalog cannot name (PokemonLegality).
    @Test func everyHoldableItemMapsToACatalogItemAndBack() {
        for item in InventoryItem.allCases where item.isHoldable {
            #expect(LocalBattleCatalog.abilityMetadata.itemNames[item.heldID] != nil, "\(item)")
            #expect(InventoryItem(heldID: item.heldID) == item, "\(item)")
        }
        #expect(InventoryItem.paralyzeHeal.heldID == "paralyze-heal")
        #expect(InventoryItem(heldID: "lucky-punch") == nil)
    }

    /// A traded Pokémon the other Mac has not saved yet can be taken back by `undoTrade`, so its item stays put:
    /// taking it would leave a copy in the bag, giving one would lose it with the Pokémon.
    @Test func aTradeWaitingForTheOtherSaveKeepsItsHeldItem() throws {
        var game = TrainerGame()
        game.setTrainer(name: "Gold", appearance: .male)
        game.chooseLocalStarter("Squirtle", seed: 1)
        game.inventory = Inventory(stacks: [.potion: 1])
        var haunter = GamePokemon(species: "Haunter", level: 30)
        haunter.heldItem = "leftovers"
        let trade = UUID()
        #expect(game.trade(giving: try #require(game.activeID), receiving: haunter, record: (trade, UUID())) == nil)
        expectUnchanged(.unavailable, (game, haunter.id)) { $0.takeItem(from: $1) }
        expectUnchanged(.unavailable, (game, haunter.id)) { $0.giveItem(.potion, to: $1) }
        game.settleTrade(trade)
        #expect(game.takeItem(from: haunter.id) == nil)
        #expect(game.inventory.quantity(of: .leftovers) == 1)
    }

    /// Party, summary and PC lines name a held bag item in the app's language.
    @Test func aHeldBagItemIsNamedInTheAppLanguage() {
        var pet = GamePokemon(species: "Bulbasaur", level: 5)
        pet.heldItem = InventoryItem.potion.heldID
        #expect(L10n.with(.english) { pet.heldItemDisplayName } == "Potion")
        #expect(L10n.with(.korean) { pet.heldItemDisplayName } == "상처약")
        pet.heldItem = "lucky-punch"
        #expect(L10n.with(.korean) { pet.heldItemDisplayName } == LocalBattleCatalog.abilityMetadata.itemNames["lucky-punch"])
    }

    /// item_data.csv prevent_toss: only the HMs among the bag's items.
    @Test func onlyHiddenMachinesCannotBeHeld() {
        #expect(InventoryItem.allCases.filter { !$0.isHoldable } == [.hm01, .hm02, .hm03, .hm04, .hm05, .hm06, .hm07, .hm08])
    }

    @Test func givingMovesOneItemFromTheBag() {
        var (game, id) = local([.potion: 2])
        let rejection = game.giveItem(.potion, to: id)
        #expect(rejection == nil)
        #expect(game.pokemon[0].heldItem == "potion")
        #expect(game.inventory.quantity(of: .potion) == 1)
    }

    @Test func givingToAHolderReturnsTheOldItem() {
        var (game, id) = local([.potion: 1], holding: "heart-scale")
        let rejection = game.giveItem(.potion, to: id)
        #expect(rejection == nil)
        #expect(game.pokemon[0].heldItem == "potion")
        #expect(game.inventory.quantity(of: .potion) == 0)
        #expect(game.inventory.quantity(of: .heartScale) == 1)
    }

    @Test func takingReturnsTheItemToTheBag() {
        var (game, id) = local(holding: "tm02")
        let rejection = game.takeItem(from: id)
        #expect(rejection == nil)
        #expect(game.pokemon[0].heldItem == nil)
        #expect(game.inventory.quantity(of: .tm02) == 1)
    }

    private func expectUnchanged(_ expected: HeldItemRejection, _ setup: (game: TrainerGame, id: UUID),
                                 _ change: (inout TrainerGame, UUID) -> HeldItemRejection?) {
        var game = setup.game
        let rejection = change(&game, setup.id)
        #expect(rejection == expected)
        #expect(game.pokemon == setup.game.pokemon)
        #expect(game.inventory == setup.game.inventory)
    }

    @Test func rejectedChangesLeaveBagAndPokemonAlone() {
        expectUnchanged(.notInBag, local()) { $0.giveItem(.potion, to: $1) }
        expectUnchanged(.notHoldable, local([.hm01: 1])) { $0.giveItem(.hm01, to: $1) }
        expectUnchanged(.notHolding, local()) { $0.takeItem(from: $1) }
        expectUnchanged(.unavailable, local([.potion: 1])) { game, _ in game.giveItem(.potion, to: UUID()) }
        expectUnchanged(.bagFull, local([.potion: 99], holding: "potion")) { $0.takeItem(from: $1) }
        expectUnchanged(.bagFull, local([.ether: 1, .potion: 99], holding: "potion")) { $0.giveItem(.ether, to: $1) }
        expectUnchanged(.unknownItem, local(holding: "lucky-punch")) { $0.takeItem(from: $1) }
        expectUnchanged(.unknownItem, local([.potion: 1], holding: "lucky-punch")) { $0.giveItem(.potion, to: $1) }
    }

    @Test func battlesAndServerSavesRejectBothCommands() {
        var battling = local([.potion: 1], holding: "ether")
        battling.game.battle = BattleState(wild: GamePokemon(species: "Pidgey", level: 5), log: "")
        var server = local([.potion: 1], holding: "ether")
        server.game.serverAuthority = true
        for setup in [battling, server] {
            expectUnchanged(.unavailable, setup) { $0.giveItem(.potion, to: $1) }
            expectUnchanged(.unavailable, setup) { $0.takeItem(from: $1) }
        }
    }
}
