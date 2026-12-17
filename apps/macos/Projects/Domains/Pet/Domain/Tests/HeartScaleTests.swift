import Foundation
import Testing
@testable import PetDomain

struct HeartScaleTests {
    private func pokemon(_ name: String, hp: Int? = nil) -> GamePokemon {
        var pet = GamePokemon(species: name, level: 5)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        if let hp { pet.hp = hp }
        return pet
    }

    private func wildWin(seed: UInt64) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        let active = pokemon("Bulbasaur")
        var foe = pokemon("Pidgey", hp: 1)
        foe.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = seed
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([active]))
        json["activeID"] = active.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.performLocalCommand(.strike(slot: 0)) { _ in }
        #expect(game.battle == nil)
        return game
    }

    /// App choice (spec 2026-11-26): HGSS has no wild-win drop. 1 in 15 (about 6.67%) since 2026-11-27.
    @Test func wildVictoryDropsOneHeartScaleAboutOneInFifteen() throws {
        var drops = 0
        for seed in UInt64(1)...600 {
            let game = try wildWin(seed: seed)
            let count = game.inventory.quantity(of: .heartScale)
            #expect(count <= 1)
            #expect(game.message.hasPrefix("야생 포켓몬과의 배틀에서 승리했다!"))
            #expect(game.message.hasSuffix("\n하트비늘을 손에 넣었다!") == (count == 1))
            drops += count
        }
        #expect((25...52).contains(drops)) // 600 wins: about 40 at 1/15, about 60 at the old 10%.
    }

    @Test func heartScaleSurvivesTheSaveAndSitsInTheItemsPocket() throws {
        var game = TrainerGame()
        game.inventory.add(.heartScale, count: 3)
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(loaded.inventory.quantity(of: .heartScale) == 3)
        #expect(loaded.inventory.bagItems(in: .items) == [.heartScale])
        #expect(loaded.inventory.fieldBagPockets.contains(.items))
        #expect(InventoryItem.heartScale.displayName == "하트비늘")
    }

    private func local(_ species: String, level: Int) -> TrainerGame {
        var game = TrainerGame()
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 42)
        pet.refreshLocalStats(random: &random)
        game.pokemon = [pet]
        game.activeID = pet.id
        return game
    }

    /// HGSS MoveRelearner_GetEligibleLevelUpMoves: learnset order, Lv.1 moves included, known moves left out.
    @Test func relearnableMovesFollowTheLearnsetUpToTheCurrentLevel() throws {
        let game = local("Bulbasaur", level: 20)
        let pet = try #require(game.pokemon.first)
        #expect(pet.moves.compactMap(\.moveId) == [77, 79, 36, 75])
        #expect(game.relearnableMoves(for: pet.id).compactMap(\.moveId) == [33, 45, 73, 22])
    }

    /// App choice (2026-12-17): unlike HGSS, earlier stages' level-up moves up to the current level count too.
    @Test func evolvedSpeciesRememberPreEvolutionMovesUpToTheirLevel() throws {
        let raichu = local("Raichu", level: 60)
        let raichuID = try #require(raichu.pokemon.first?.id)
        #expect(raichu.relearnableMoves(for: raichuID).contains { $0.moveId == 87 }) // Pikachu's Thunder
        let arcanine = local("Arcanine", level: 100)
        let arcanineID = try #require(arcanine.pokemon.first?.id)
        let moves = arcanine.relearnableMoves(for: arcanineID).compactMap(\.moveId)
        #expect(moves.contains(53)) // Growlithe's Flamethrower
        #expect(moves.count == Set(moves).count)
        let young = local("Arcanine", level: 5)
        let youngID = try #require(young.pokemon.first?.id)
        #expect(!young.relearnableMoves(for: youngID).contains { $0.moveId == 53 })
    }

    /// App choices: every remembered move is listed (2026-11-27; HGSS stops at 20), earlier stages included
    /// (2026-12-17), exactly the level-up set the trade check accepts.
    @Test func everyKantoSpeciesListsEveryForgottenLevelUpMoveAndAllArePlayable() {
        for species in KantoSpecies.catalog {
            let game = local(species.name, level: 100)
            let moves = game.relearnableMoves(for: game.pokemon[0].id)
            let legal = PokemonLegality.levelUpMoves(lineage: PokemonLegality.lineage(of: species.dexNumber), level: 100)
            let known = Set(game.pokemon[0].moves.compactMap(\.moveId))
            #expect(Set(moves.compactMap(\.moveId)) == legal.subtracting(known), "\(species.name)")
            #expect(moves.count == legal.subtracting(known).count, "\(species.name)")
            // The 32 Johto moves (baby moves included) become playable in stage 2 Tasks 3-6; then drop this filter.
            let playable = moves.filter { !LocalMoveCatalog.johtoMoveIDs.contains($0.moveId ?? 0) }
            #expect(playable.allSatisfy { $0.supported == true }, "\(species.name)")
        }
    }

    /// Earlier stages include baby Pokémon: Raichu remembers Pichu's Charm and Sweet Kiss.
    @Test func heartScalesListBabyMoves() throws {
        let game = local("Raichu", level: 30)
        let moves = game.relearnableMoves(for: try #require(game.pokemon.first?.id)).compactMap(\.moveId)
        #expect(moves.contains(204) && moves.contains(186))
    }

    /// A Pokémon that remembers any listed move still passes the trade check, for all 251 species.
    @Test func everyRelearnableMoveIsLegal() {
        for species in KantoSpecies.catalog {
            let game = local(species.name, level: 100)
            let pet = game.pokemon[0]
            for move in game.relearnableMoves(for: pet.id) {
                var taught = pet
                if taught.moves.count < 4 { taught.moves.append(move) } else { taught.moves[0] = move }
                #expect(taught.followsGameRules, "\(species.name) \(move.name)")
            }
        }
    }

    @Test func relearningTakesOneHeartScaleAndGivesAFullPPMove() throws {
        var game = local("Bulbasaur", level: 20)
        let id = try #require(game.pokemon.first?.id)
        do { let taught = game.relearnMove(33, to: id, replacing: 0); #expect(!taught) }
        game.inventory.add(.heartScale, count: 2)
        do { let taught = game.relearnMove(77, to: id, replacing: 0); #expect(!taught) }
        do { let taught = game.relearnMove(33, to: id, replacing: 4); #expect(!taught) }
        do { let taught = game.relearnMove(33, to: id, replacing: 0); #expect(taught) }
        let tackle = game.pokemon[0].moves[0]
        #expect(tackle.moveId == 33 && tackle.pp == tackle.maxPP && tackle.ppUps == 0)
        #expect(game.inventory.quantity(of: .heartScale) == 1)
        #expect(!game.relearnableMoves(for: id).contains { $0.moveId == 33 })
        #expect(game.relearnableMoves(for: id).contains { $0.moveId == 77 })
    }

    @Test func relearningWithFewerThanFourMovesFillsTheNextSlot() throws {
        var game = local("Bulbasaur", level: 20)
        game.pokemon[0].moves.removeLast(2)
        game.inventory.add(.heartScale)
        let id = game.pokemon[0].id
        do { let taught = game.relearnMove(33, to: id, replacing: 0); #expect(!taught) }
        do { let taught = game.relearnMove(33, to: id, replacing: 2); #expect(taught) }
        #expect(game.pokemon[0].moves.compactMap(\.moveId) == [77, 79, 33])
        #expect(game.inventory.quantity(of: .heartScale) == 0)
    }
}
