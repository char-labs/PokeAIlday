import Foundation
import Testing
@testable import PetDomain

struct BattleHeldItemTests {
    private let splash = 150, trick = 271, knockOff = 282, covet = 343, switcheroo = 415

    private func pet(_ species: String, moves: [Int], level: Int = 50, holding: String? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        pet.heldItem = holding
        return pet
    }

    private func game(_ player: GamePokemon, against wild: GamePokemon) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var battle = BattleState(wild: wild, log: "")
        battle.localRandomState = 7
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["activeID"] = player.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func reloaded(_ game: TrainerGame) throws -> TrainerGame {
        try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
    }

    /// HGSS BattleIOCmd_UpdatePartyMon skips the held item of a knocked-off Pokémon.
    @Test func aKnockedOffItemIsGoneForTheBattleAndReturnsAfterIt() throws {
        var player = try pet("Snorlax", moves: [splash], holding: "potion")
        player.moves.append(.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special"))
        var game = try game(player, against: try pet("Pidgey", moves: [knockOff], level: 10))
        game.performLocalCommand(.strike(slot: 0)) { _ in }
        try #require(game.battle != nil)
        #expect(game.pokemon[0].heldItem == nil)
        game = try reloaded(game)
        #expect(game.pokemon[0].heldItem == nil)
        game.performLocalCommand(.strike(slot: 1)) { _ in }
        try #require(game.battle == nil)
        #expect(game.pokemon[0].heldItem == "potion")
        #expect(game.pokemon[0].knockedOffItem == nil)
    }

    /// Recycle can hand a knocked-off Pokémon an item again; the party keeps the first one.
    @Test func aSecondKnockOffKeepsTheFirstItem() throws {
        var player = try pet("Snorlax", moves: [splash], holding: "sitrus-berry")
        player.knockedOffItem = "potion"
        var game = try game(player, against: try pet("Pidgey", moves: [knockOff], level: 10))
        game.performLocalCommand(.strike(slot: 0)) { _ in }
        #expect(game.pokemon[0].heldItem == nil)
        #expect(game.pokemon[0].knockedOffItem == "potion")
    }

    /// A Focus Sash spent on the Knock Off hit itself is used up, not knocked off.
    @Test func anItemSpentOnTheKnockOffHitStaysGone() throws {
        var game = try game(try pet("Rattata", moves: [splash], level: 5, holding: "focus-sash"),
                            against: try pet("Machamp", moves: [knockOff], level: 100))
        game.performLocalCommand(.strike(slot: 0)) { _ in }
        try #require(game.battle != nil)
        #expect(game.pokemon[0].hp == 1)
        #expect(game.pokemon[0].heldItem == nil)
        game.battle = nil
        #expect(game.pokemon[0].heldItem == nil)
    }

    @Test func escapingAlsoReturnsTheItem() throws {
        var game = try game(try pet("Snorlax", moves: [100], holding: "potion"),
                            against: try pet("Pidgey", moves: [knockOff], level: 10))
        game.pokemon[0].heldItem = nil
        game.pokemon[0].knockedOffItem = "potion"
        game.performLocalCommand(.runAway) { _ in }
        try #require(game.battle == nil)
        #expect(game.pokemon[0].heldItem == "potion")
    }

    /// BtlCmd_TryStealItem and BtlCmd_TrySwapItems refuse a knocked-off Pokémon.
    @Test func aKnockedOffPokemonCannotGetAnotherItemInTheBattle() throws {
        for move in [covet, trick, switcheroo] {
            var player = try pet("Snorlax", moves: [move], level: 5)
            player.knockedOffItem = "potion"
            var game = try game(player, against: try pet("Snorlax", moves: [splash], holding: "ether"))
            game.performLocalCommand(.strike(slot: 0)) { _ in }
            try #require(game.battle != nil)
            #expect(game.pokemon[0].heldItem == nil, "\(move)")
            #expect(game.battle?.wild.heldItem == "ether", "\(move)")
        }
    }

    /// Battle-only state never crosses a trade or enters a nearby battle, so no one can smuggle an unchecked item in.
    @Test func aKnockedOffItemNeverLeavesTheSave() throws {
        var player = GamePokemon(species: "Snorlax", level: 50)
        var random = LocalBattleRandom(state: 1)
        player.refreshLocalStats(random: &random)
        player.knockedOffItem = "not-an-item"
        var game = TrainerGame()
        game.pokemon = [player]
        #expect(try #require(game.pokemonForTrade(player.id)).knockedOffItem == nil)
        #expect(try #require(PokemonLegality.verified(player)).knockedOffItem == nil)
        let party = try #require(LinkBattleParty.prepared([player], rule: .single))
        #expect(party[0].knockedOffItem == nil)
    }

    /// Pickup is off until the bag knows its items (issue #3); items found before that stay with the holder.
    @Test func pickupFindsNothingAfterABattle() throws {
        for held in [nil, "nugget"] as [String?] {
            for seed in 1...60 {
                var meowth = try pet("Meowth", moves: [], holding: held)
                meowth.ability = GameAbility(catalogVersion: "test", dexNumber: 52, slot: 1, abilityId: 53, identifier: "pickup", displayName: "픽업", supported: true)
                meowth.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
                for (command, gym) in [(.strike(slot: 0), false), (.strike(slot: 0), true), (.capture(ball: .masterBall), false)] as [(GameCommand, Bool)] {
                    var game = try game(meowth, against: try pet("Pidgey", moves: [splash], level: 10))
                    game.battle?.localRandomState = UInt64(seed)
                    if gym { game.battle?.gym = GymChallenge(gymId: "boulder", remainingOpponents: [], opponentCount: 1) }
                    game.inventory.add(.masterBall)
                    game.performLocalCommand(command) { _ in }
                    try #require(game.battle == nil)
                    let saved = try reloaded(game)
                    #expect(saved.pokemon[0].heldItem == held, "\(command) gym \(gym) holding \(held ?? "nothing") seed \(seed)")
                    #expect(saved.pokemon[0].ability?.identifier == "pickup")
                    #expect(saved.gymBadgeTier == (gym ? 1 : 0))
                }
            }
        }
    }

    /// HGSS fails these for the enemy side outside link battles.
    @Test func opponentsCannotTakeOrSwapThePlayersItem() throws {
        for move in [covet, trick, switcheroo] {
            var game = try game(try pet("Snorlax", moves: [splash], holding: "potion"),
                                against: try pet("Pidgey", moves: [move], level: 10))
            game.performLocalCommand(.strike(slot: 0)) { _ in }
            try #require(game.battle != nil)
            #expect(game.pokemon[0].heldItem == "potion", "\(move)")
            #expect(game.battle?.wild.heldItem == nil, "\(move)")
        }
    }

    @Test func thePlayerCanStillTakeAndSwap() throws {
        for (move, left) in [(covet, nil), (trick, "potion"), (switcheroo, "potion")] as [(Int, String?)] {
            var game = try game(try pet("Pidgey", moves: [move], level: 5, holding: left),
                                against: try pet("Snorlax", moves: [splash], holding: "ether"))
            game.performLocalCommand(.strike(slot: 0)) { _ in }
            try #require(game.battle != nil)
            #expect(game.pokemon[0].heldItem == "ether", "\(move)")
            #expect(game.battle?.wild.heldItem == left, "\(move)")
        }
    }

    @Test func bothLinkSidesCanTakeAndSwap() throws {
        for move in [covet, trick, switcheroo] {
            for requesterAttacks in [true, false] {
                let attacker = try pet("Pidgey", moves: [move], level: 10), holder = try pet("Snorlax", moves: [splash], holding: "potion")
                let context = LinkBattleContext(battleID: UUID(), requester: UUID(), accepter: UUID(), rule: .single, size: .three)
                var engine = LinkBattleEngine(context: context, requesterParty: [requesterAttacks ? attacker : holder],
                                              accepterParty: [requesterAttacks ? holder : attacker], seed: 3, viewer: .requester)
                _ = engine.apply(.move(slot: 0), from: .requester)
                _ = engine.apply(.move(slot: 0), from: .accepter)
                #expect(engine.game.pokemon[0].heldItem == (requesterAttacks ? "potion" : nil), "\(move)")
                #expect(engine.game.battle?.wild.heldItem == (requesterAttacks ? nil : "potion"), "\(move)")
            }
        }
    }

    /// The end of the battle only restores the party, so the box needs its own restore.
    @Test func aPokemonCaughtIntoTheBoxGetsItsKnockedOffItemBack() throws {
        var wild = try pet("Pidgey", moves: [splash], level: 10)
        wild.knockedOffItem = "ether"
        var game = try game(try pet("Snorlax", moves: [splash]), against: wild)
        while game.pokemon.count < TrainerGame.maximumPokemonCount { game.pokemon.append(try pet("Pidgey", moves: [splash])) }
        game.inventory.add(.masterBall)
        game.performLocalCommand(.capture(ball: .masterBall)) { _ in }
        try #require(game.battle == nil)
        let caught = try #require(game.storage.boxes[0].slots[0])
        #expect(caught.heldItem == "ether")
        #expect(caught.knockedOffItem == nil)
    }
}
