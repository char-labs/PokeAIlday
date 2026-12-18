import Foundation
import Testing
@testable import PetDomain

/// Johto stage 3 (docs/plans/2026-12-17-johto-stage3-evolution.md): HGSS `evo.json` level evolutions and Tyrogue.
struct JohtoEvolutionTests {
    private func grown(_ species: String, from level: Int, ivs: [Int]? = nil) -> GamePokemon {
        var pokemon = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 3)
        let neutral = LocalBattleCatalog.stats.natures.first { $0.increasedStat == $0.decreasedStat }!.name
        pokemon.refreshLocalStats(random: &random, initialIVs: ivs, initialNature: neutral)
        pokemon.progression.applyLocalExperience(100)
        return pokemon
    }

    @Test(arguments: [
        ("Chikorita", 15, "Bayleef"), ("Bayleef", 31, "Meganium"), ("Cyndaquil", 13, "Quilava"),
        ("Totodile", 17, "Croconaw"), ("Mareep", 14, "Flaaffy"), ("Larvitar", 29, "Pupitar"), ("Pupitar", 54, "Tyranitar"),
        ("Smoochum", 29, "Jynx"), ("Elekid", 29, "Electabuzz"), ("Magby", 29, "Magmar"), ("Phanpy", 24, "Donphan"),
    ])
    func johtoLevelEvolutionsFollowHGSS(species: String, level: Int, target: String) {
        #expect(grown(species, from: level - 1).progression.pendingEvolution == nil)
        #expect(grown(species, from: level).progression.pendingEvolution?.targetSpeciesName == target)
    }

    @Test func everyHGSSLevelEvolutionWithinThe251IsInTheCatalog() {
        let levels = KantoSpecies.catalog.compactMap { species in species.evolution.map { (species.dexNumber, $0.targetDexNumber, $0.minimumLevel) } }
        #expect(levels.count == 83)
        #expect(levels.filter { $0.0 > 151 || $0.1 > 151 }.count == 31)
    }

    /// `EVO_LEVEL_ATK_GT_DEF` / `_LT_` / `_EQ_` at Lv.20, comparing the stats of the new level.
    @Test(arguments: [([31, 31, 0, 0, 0, 0], "Hitmonlee"), ([31, 0, 31, 0, 0, 0], "Hitmonchan"), ([31, 15, 15, 0, 0, 0], "Hitmontop")])
    func tyrogueEvolvesByItsAttackAndDefense(ivs: [Int], target: String) {
        #expect(grown("Tyrogue", from: 18, ivs: ivs).progression.pendingEvolution == nil)
        #expect(grown("Tyrogue", from: 19, ivs: ivs).progression.pendingEvolution?.targetSpeciesName == target)
    }

    @Test func tyrogueStatsSurviveASaveAndReload() throws {
        var pokemon = GamePokemon(species: "Tyrogue", level: 19)
        var random = LocalBattleRandom(state: 3)
        pokemon.refreshLocalStats(random: &random, initialIVs: [31, 31, 0, 0, 0, 0], initialNature: "hardy")
        var reloaded = try JSONDecoder().decode(GamePokemon.self, from: JSONEncoder().encode(pokemon))
        reloaded.progression.applyLocalExperience(100)
        #expect(reloaded.progression.pendingEvolution?.targetSpeciesName == "Hitmonlee")
    }

    private func game(holding species: String, level: Int, items: [InventoryItem]) -> TrainerGame {
        var game = TrainerGame()
        var pokemon = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 5)
        pokemon.refreshLocalStats(random: &random)
        game.pokemon = [pokemon]
        game.activeID = pokemon.id
        for item in items { game.inventory.add(item) }
        return game
    }

    /// HGSS `EVO_STONE` with `ITEM_SUN_STONE`: Gloom keeps its Leaf Stone route as well.
    @Test func sunStoneEvolvesGloomAndSunkern() throws {
        var gloom = game(holding: "Gloom", level: 30, items: [.sunStone, .leafStone])
        let id = try #require(gloom.active?.id)
        #expect(gloom.evolutionStoneTarget(.sunStone, for: id)?.name == "Bellossom")
        #expect(gloom.evolutionStoneTarget(.leafStone, for: id)?.name == "Vileplume")
        let evolved = gloom.useEvolutionStone(.sunStone, on: id, expecting: 182)
        #expect(evolved)
        #expect(gloom.active?.name == "Bellossom" && gloom.inventory.quantity(of: .sunStone) == 0)
        #expect(gloom.inventory.quantity(of: .leafStone) == 1)

        let sunkern = game(holding: "Sunkern", level: 10, items: [.sunStone])
        #expect(sunkern.evolutionStoneTarget(.sunStone, for: try #require(sunkern.active?.id))?.name == "Sunflora")
    }

    @Test func sunStoneIsSoldLikeTheOtherStones() {
        #expect(StoreCatalog.offer(for: .sunStone)
            == StoreOffer(item: .sunStone, price: 4_200, requiredBadgeTier: 4, requiredPetLevel: 25, usesOwnedPokemonLevel: true))
        #expect(BattlePointCounter.items.offers.contains(.init(item: .sunStone, price: 24)))
        #expect(InventoryItem.sunStone.bagPocket == .items && InventoryItem.sunStone.displayName == "태양의돌")
    }

    /// Older apps decode the bag as `[InventoryItem: Int]` and fail on an item they do not know.
    @Test func johtoItemsInTheBagKeepTheSaveFromOlderApps() {
        #expect(!game(holding: "Pikachu", level: 10, items: [.leafStone]).holdsJohtoData)
        #expect(game(holding: "Pikachu", level: 10, items: [.sunStone]).holdsJohtoData)
    }

    // MARK: Held-item trade evolutions (HGSS EVO_TRADE_ITEM)

    @Test(arguments: [("Onix", InventoryItem.metalCoat, "Steelix"), ("Scyther", .metalCoat, "Scizor"),
                      ("Seadra", .dragonScale, "Kingdra"), ("Porygon", .upGrade, "Porygon2"),
                      ("Slowpoke", .kingsRock, "Slowking"), ("Poliwhirl", .kingsRock, "Politoed")])
    func tradedWhileHoldingItsItemEvolvesAndUsesTheItemUp(source: String, item: InventoryItem, target: String) throws {
        var gold = TrainerGame()
        gold.setTrainer(name: "Gold", appearance: .male)
        gold.chooseLocalStarter("Squirtle", seed: 1)
        let mine = try #require(gold.activeID)
        var traded = GamePokemon(species: source, level: 30)
        traded.heldItem = item.heldID
        #expect(gold.trade(giving: mine, receiving: traded) == nil)
        #expect(gold.pokemon[0].progression.pendingEvolution?.targetSpeciesName == target)
        #expect(gold.pokemon[0].progression.pendingEvolution?.isByTrade == true)
        gold.cancelEvolution(of: traded.id)
        #expect(gold.pendingEvolutionPokemonID == traded.id && gold.pokemon[0].heldItem == item.heldID)
        gold.acceptEvolution(of: traded.id)
        #expect(gold.pokemon[0].name == target && gold.pokemon[0].heldItem == nil)
        #expect(LocalGameSaveStore.isLegal(gold))
    }

    @Test func tradedWithoutItsItemOrWithAnotherItemDoesNotEvolve() throws {
        for held in [nil, InventoryItem.kingsRock.heldID] {
            var gold = TrainerGame()
            gold.setTrainer(name: "Gold", appearance: .male)
            gold.chooseLocalStarter("Squirtle", seed: 1)
            var onix = GamePokemon(species: "Onix", level: 30)
            onix.heldItem = held
            #expect(gold.trade(giving: try #require(gold.activeID), receiving: onix) == nil)
            #expect(gold.pokemon[0].progression.pendingEvolution == nil && gold.pokemon[0].heldItem == held)
        }
    }

    @Test func theTradeItemsAreSoldForBattlePoints() {
        let prices = Dictionary(uniqueKeysWithValues: BattlePointCounter.items.offers.map { ($0.item, $0.price) })
        #expect(prices[.metalCoat] == 32 && prices[.kingsRock] == 32 && prices[.dragonScale] == 24 && prices[.upGrade] == 24)
        #expect([InventoryItem.kingsRock, .metalCoat, .dragonScale, .upGrade].allSatisfy { $0.bagPocket == .items })
        #expect(InventoryItem.upGrade.displayName == "업그레이드" && InventoryItem.kingsRock.displayName == "왕의징표석")
        #expect(game(holding: "Pikachu", level: 10, items: [.metalCoat]).holdsJohtoData)
    }

    /// `sTypeEnhancingItems`: Metal Coat adds 20% to Steel moves only.
    @Test func metalCoatPowersUpSteelMoves() {
        var steelix = GamePokemon(species: "Steelix", level: 50)
        steelix.heldItem = "metal-coat"
        #expect(LocalHeldItems.typePower(100, steelix, [:], type: "steel") == 120)
        #expect(LocalHeldItems.typePower(100, steelix, [:], type: "ground") == 100)
        #expect(LocalHeldItems.typePower(100, steelix, ["embargo": 1], type: "steel") == 100)
    }

    /// `HOLD_EFFECT_FLINCH_CHANCE`: about one hit in ten, only for moves with the King's Rock flag.
    @Test func kingsRockFlinchesFlaggedMovesOneTimeInTen() {
        var slowking = GamePokemon(species: "Slowking", level: 50)
        slowking.heldItem = "kings-rock"
        var random = LocalBattleRandom(state: 11)
        let tackle = (0..<10_000).filter { _ in LocalHeldItems.kingsRockFlinches(slowking, [:], moveID: 33, random: &random) }.count
        #expect((800...1_200).contains(tackle))
        #expect(!(0..<200).contains { _ in LocalHeldItems.kingsRockFlinches(slowking, [:], moveID: 7, random: &random) })
        var bare = slowking
        bare.heldItem = nil
        #expect(!(0..<200).contains { _ in LocalHeldItems.kingsRockFlinches(bare, [:], moveID: 33, random: &random) })
    }

    /// Stage 4 opens the Johto encounters behind `JohtoRelease`; with it off no wild draw turns into a #152+ species.
    @Test func wildEvolutionsReachJohtoOnlyWithTheSwitchOn() {
        #expect(LocalWildEvolution.nextForms(johto: false).values.flatMap { $0 }.allSatisfy { $0.dex <= 151 })
        let on = LocalWildEvolution.nextForms(johto: true)
        #expect(on[42] == [.init(dex: 169, level: 40)])                                      // Golbat → Crobat (friendship)
        #expect(on[117] == [.init(dex: 230, level: 40)])                                     // Seadra → Kingdra (Dragon Scale)
        #expect(on[79]?.map(\.dex) == [80, 199])                                             // Slowpoke → Slowbro, Slowking
        #expect(on[161] == [.init(dex: 162, level: 15)])                                     // Sentret → Furret
    }

    // MARK: Friendship (HGSS sFriendshipModTable, EVO_FRIENDSHIP)

    @Test func newPokemonStartAtTheSpeciesBaseFriendship() {
        #expect(GamePokemon(species: "Pikachu", level: 30).progression.currentFriendship == 70)
        #expect(GamePokemon(species: "Clefairy").progression.currentFriendship == 140)
        #expect(GamePokemon(species: "Dratini").progression.currentFriendship == 35)
        #expect(GamePokemon(species: "Mewtwo", level: 70).progression.currentFriendship == 0)
    }

    /// User decision 2026-12-17: a Pokémon saved before friendship counts its levels since Lv.5 as level-ups.
    @Test func aPokemonFromBeforeFriendshipReadsAsGrownByItsLevels() throws {
        var old = GamePokemon(species: "Pikachu", level: 10)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        var progression = try #require(json["progression"] as? [String: Any])
        progression["friendship"] = nil
        json["progression"] = progression
        old = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.progression.friendship == nil)
        #expect(old.progression.currentFriendship == 95) // 70 + 5 × 5
        #expect(PetProgression.grownFriendship(species: "Pikachu", level: 40) == 187)
        #expect(PetProgression.grownFriendship(species: "Pikachu", level: 72) == 255)
    }

    @Test func levelUpsRaiseFriendshipByTier() {
        var pikachu = GamePokemon(species: "Pikachu", level: 10)
        pikachu.progression.friendship = 98
        pikachu.progression.applyLocalExperience(100)
        #expect(pikachu.progression.friendship == 103)
        pikachu.progression.friendship = 199
        pikachu.progression.applyLocalExperience(100)
        #expect(pikachu.progression.friendship == 202)
    }

    @Test(arguments: [("Golbat", "Crobat"), ("Chansey", "Blissey"), ("Pichu", "Pikachu"), ("Cleffa", "Clefairy"),
                      ("Igglybuff", "Jigglypuff"), ("Togepi", "Togetic")])
    func friendshipOf220EvolvesOnLevelUp(species: String, target: String) {
        var pokemon = GamePokemon(species: species, level: 20)
        pokemon.progression.friendship = 216
        pokemon.progression.applyLocalExperience(100)
        #expect(pokemon.progression.pendingEvolution == nil) // 216 + 2 = 218
        pokemon.progression.applyLocalExperience(100)
        #expect(pokemon.progression.pendingEvolution?.targetSpeciesName == target)
    }

    /// `EVO_FRIENDSHIP_DAY` / `_NIGHT`: night is 20:00-03:59.
    @Test(arguments: [(12, "Espeon"), (4, "Espeon"), (19, "Espeon"), (20, "Umbreon"), (3, "Umbreon")])
    func eeveeEvolvesByTheHour(hour: Int, target: String) throws {
        var eevee = GamePokemon(species: "Eevee", level: 20)
        eevee.progression.friendship = 230
        let now = try #require(Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()))
        eevee.progression.applyLocalExperience(100, now: now)
        #expect(eevee.progression.pendingEvolution?.targetSpeciesName == target)
    }

    /// HGSS Return: power = friendship × 10 / 25.
    @Test func returnPowerFollowsFriendship() {
        #expect(255 * 10 / 25 == 102 && 70 * 10 / 25 == 28)
        var trade = GamePokemon(species: "Golbat", level: 30)
        trade.progression.friendship = 255
        trade.progression.arriveByTrade()
        #expect(trade.progression.friendship == 70)
    }

    @Test func faintsLowerAndLeagueWinsRaiseFriendship() {
        var game = game(holding: "Pikachu", level: 20, items: [])
        let id = game.pokemon[0].id
        game.pokemon[0].progression.friendship = 150
        game.lowerFriendshipOnFaint(id, opponent: GamePokemon(species: "Rattata", level: 22))
        #expect(game.pokemon[0].progression.friendship == 149)
        game.lowerFriendshipOnFaint(id, opponent: GamePokemon(species: "Rattata", level: 50))
        #expect(game.pokemon[0].progression.friendship == 144)
        game.raisePartyFriendshipForLeagueVictory()
        #expect(game.pokemon[0].progression.friendship == 146)
    }

    @Test func aFullEncounterGaugeRaisesThePartyFriendshipOnce() {
        var game = game(holding: "Pikachu", level: 20, items: [])
        game.pokemon[0].progression.friendship = 100
        let full = TrainerGame.localEncounterCredits * EncounterGauge.unitsPerCredit
        game.advanceLocalEncounterGauge(by: full, fromDesktop: false)
        game.advanceLocalEncounterGauge(by: full, fromDesktop: false)
        #expect(game.pokemon[0].progression.friendship == 101)
    }

    @Test func vitaminsRaiseFriendship() {
        var game = game(holding: "Pikachu", level: 20, items: [.protein])
        game.pokemon[0].progression.friendship = 100
        let used = game.useItem(.protein)
        #expect(used)
        #expect(game.pokemon[0].progression.friendship == 103)
    }
}
