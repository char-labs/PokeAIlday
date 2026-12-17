import Foundation
import Testing
@testable import PetDomain

struct EvolutionStoneTests {
    private func eevee() -> TrainerGame {
        var game = TrainerGame()
        var pokemon = GamePokemon(species: "Eevee", level: 20)
        var random = LocalBattleRandom(state: 42)
        pokemon.refreshLocalStats(random: &random)
        pokemon.hp -= 5
        game.pokemon = [pokemon]
        game.activeID = pokemon.id
        game.caughtSpecies = [133]
        return game
    }

    @Test(arguments: [4, 8])
    func eligibleLegacySaveReceivesShopNoticeOnce(badges: Int) throws {
        var game = eevee()
        game.earnedGymBadges = GymBadge.allCases.prefix(badges).map { .init(badge: $0, earnedAt: Date()) }
        let earlyNotice = game.takeEvolutionStoneNotice()
        #expect(earlyNotice == nil)
        game.pokemon.append(GamePokemon(species: "Pikachu", level: 25))
        try #require(game.deposit(partyIndex: 1, toBox: 2) == nil)
        let oldSave = try JSONEncoder().encode(game)
        #expect(!String(decoding: oldSave, as: UTF8.self).contains("hasAnnouncedEvolutionStones"))
        var loaded = try JSONDecoder().decode(TrainerGame.self, from: oldSave)
        let notice = loaded.takeEvolutionStoneNotice()
        #expect(notice == L10n.t("이제 프렌들리숍에서 진화의 돌을 살 수 있어요."))
        var reopened = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(loaded))
        let repeated = reopened.takeEvolutionStoneNotice()
        #expect(repeated == nil)
    }

    @Test func purchaseAndEvolutionUpdateTheSamePokemon() throws {
        var game = eevee()
        let original = try #require(game.active)
        let stones = Set(KantoSpecies.stoneEvolutions.keys)
        func visibleStones(_ game: TrainerGame) -> Set<InventoryItem> {
            Set(StoreCatalog.visibleOffers(in: game).map(\.item)).intersection(stones)
        }
        game.earnedGymBadges = GymBadge.allCases.prefix(3).map { .init(badge: $0, earnedAt: Date()) }
        game.pokemon.append(GamePokemon(species: "Pikachu", level: 25))
        try #require(game.deposit(partyIndex: 1, toBox: 2) == nil)
        #expect(visibleStones(game).isEmpty)
        #expect(StoreCatalog.visibleOffers(in: game).contains { $0.item == .ultraBall })
        let purchasedWhileLocked = game.purchase(.waterStone)
        #expect(!purchasedWhileLocked)
        game.earnedGymBadges = GymBadge.allCases.prefix(4).map { .init(badge: $0, earnedAt: Date()) }
        game.hasReceivedExpShare = true // Lt. Surge is beaten, so the save has had its Exp. Share.
        #expect(visibleStones(game) == stones)
        #expect(game.purchasableQuantity(of: .waterStone) == 1)
        try #require(game.withdraw(box: 2, slot: 0) == nil)
        #expect(visibleStones(game) == stones)
        #expect(game.purchasableQuantity(of: .waterStone) == 1)
        var belowMinimum = game
        belowMinimum.pokemon[1] = GamePokemon(species: "Pikachu", level: 24)
        try #require(belowMinimum.deposit(partyIndex: 1, toBox: 2) == nil)
        #expect(visibleStones(belowMinimum).isEmpty)
        #expect(belowMinimum.purchasableQuantity(of: .waterStone) == 0)
        try #require(game.deposit(partyIndex: 1, toBox: 2) == nil)
        #expect(game.activeID == original.id)
        let purchase = game.purchase(.waterStone)
        #expect(purchase)
        #expect(game.money == 800)
        #expect(game.evolutionStoneTarget(.waterStone, for: original.id)?.dexNumber == 134)
        let before = game
        let wrongTarget = game.useEvolutionStone(.waterStone, on: original.id, expecting: 135)
        #expect(!wrongTarget)
        #expect(game == before)
        let evolvedWithStone = game.useEvolutionStone(.waterStone, on: original.id, expecting: 134)
        #expect(evolvedWithStone)

        let evolved = try #require(game.active)
        #expect(evolved.id == original.id && evolved.name == "Vaporeon")
        #expect(evolved.progression.profile.level == original.progression.profile.level)
        #expect(evolved.progression.profile.experience == original.progression.profile.experience)
        #expect(evolved.serverStats?.dexNumber == 134 && evolved.ability?.dexNumber == 134)
        #expect(evolved.ability?.identifier == "water-absorb")
        #expect(evolved.serverStats?.ivs == original.serverStats?.ivs)
        #expect(evolved.serverStats?.nature == original.serverStats?.nature)
        #expect(evolved.maxHP > original.maxHP && evolved.maxHP - evolved.hp == 5)
        #expect(game.caughtSpecies.contains(134))
        #expect(game.inventory.quantity(of: .waterStone) == 0)
        let repeatUse = game.useEvolutionStone(.waterStone, on: original.id, expecting: 134)
        #expect(!repeatUse)
        let save = LocalGameSaveStore(url: URL(fileURLWithPath: "/unused"))
        #expect(try save.decode(save.encode(game)).game == game)
    }

    @Test func stoneRoutesAreRestrictedToKantoAndBattleCannotSpend() throws {
        let routes = KantoSpecies.stoneEvolutions
        #expect(routes.values.reduce(0) { $0 + $1.count } == 18)
        // The Sun Stone (Johto stage 3) leads to Bellossom and Sunflora; every other stone stays within #1-151.
        #expect(routes[.sunStone] == [44: 182, 191: 192])
        #expect(routes.filter { $0.key != .sunStone }.values.flatMap { Array($0.keys) + Array($0.values) }.allSatisfy { (1...151).contains($0) })
        #expect(routes[.fireStone]?[133] == 136 && routes[.thunderStone]?[133] == 135 && routes[.leafStone]?[133] == nil)
        #expect(PokemonLegality.lineage(of: 62).isSuperset(of: [60, 61, 62]))
        var game = eevee()
        let id = try #require(game.activeID)
        game.inventory.add(.fireStone)
        game.battle = BattleState(wild: GamePokemon(species: "Pidgey", level: 4), log: "")
        let usedInBattle = game.useEvolutionStone(.fireStone, on: id, expecting: 136)
        #expect(!usedInBattle)
        #expect(game.inventory.quantity(of: .fireStone) == 1)
    }
}
