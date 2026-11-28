import Foundation
import Testing
@testable import PetDomain

struct LinkBattleRulesTests {
    private func pokemon(_ species: String, level: Int, seed: UInt64 = 7) -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: seed)
        pet.refreshLocalStats(random: &random)
        return pet
    }

    private func adventure() -> TrainerGame {
        var game = TrainerGame()
        game.setTrainer(name: "Gold", appearance: .male)
        game.chooseLocalStarter("Squirtle", seed: 1)
        return game
    }

    @Test func sizeRulesCountExactlyOrFreely() {
        for count in 0...7 {
            #expect(LinkBattleSize.three.allowsEntry(count: count) == (count == 3))
            #expect(LinkBattleSize.six.allowsEntry(count: count) == (count == 6))
            #expect(LinkBattleSize.free.allowsEntry(count: count) == (1...6).contains(count))
        }
    }

    @Test func aShortPartyCannotUseTheSize() {
        #expect(!LinkBattleSize.three.allowsParty(count: 2) && !LinkBattleSize.six.allowsParty(count: 2))
        #expect(LinkBattleSize.free.allowsParty(count: 2))
        #expect(LinkBattleSize.three.allowsParty(count: 3) && LinkBattleSize.three.allowsParty(count: 6))
        #expect(!LinkBattleSize.six.allowsParty(count: 5) && LinkBattleSize.six.allowsParty(count: 6))
        #expect(!LinkBattleSize.free.allowsParty(count: 0))
    }

    @Test func blockersMatchTradesButSpeakOfBattle() throws {
        var game = adventure()
        #expect(game.linkBattleBlocker == nil)
        let wild = GamePokemon(species: "Pidgey", level: 5)
        game.pendingEncounter = WildEncounter(pokemon: wild, createdAt: Date())
        #expect(game.linkBattleBlocker == nil)
        game.pendingCapturedPokemon = wild
        #expect(game.linkBattleBlocker == .capturePending)
        game.pendingCapturedPokemon = nil
        let kadabra = GamePokemon(species: "Kadabra", level: 30)
        let starter = game.pokemon[0]
        game.pokemon[0] = kadabra
        game.pokemon[0].progression.arriveByTrade()
        game.activeID = kadabra.id
        #expect(game.linkBattleBlocker == .evolutionPending)
        game.pokemon[0] = starter
        game.activeID = starter.id
        let pendingMove = try #require(LocalMoveCatalog.data.moves.first)
        game.pokemon[0].learning = MoveLearningState(catalogVersion: "hgss-local-v1", level: 5, species: 7, processed: [], pending: [pendingMove])
        #expect(game.linkBattleBlocker == .learningPending)
        game.pokemon[0].learning = nil
        game.nicknameOfferID = game.activeID
        #expect(game.linkBattleBlocker == .nicknamePending)
        game.nicknameOfferID = nil
        game.battle = BattleState(wild: wild, log: "")
        #expect(game.linkBattleBlocker == .battleInProgress)
        #expect(LinkBattleBlocker.battleInProgress.message == L10n.t("배틀 중이에요.\n배틀을 마친 뒤 대전해 주세요."))
        var noCard = TrainerGame(); noCard.chooseLocalStarter("Squirtle", seed: 1)
        #expect(noCard.linkBattleBlocker == .noTrainerCard)
        game.battle = nil
        game.serverAuthority = true
        #expect(game.linkBattleBlocker == .localAdventureRequired)
    }

    @Test func everyBlockerHasItsOwnMessage() {
        let all: [LinkBattleBlocker] = [.localAdventureRequired, .noTrainerCard, .battleInProgress, .capturePending,
                                        .evolutionPending, .nicknamePending, .learningPending]
        #expect(Set(all.map(\.message)).count == all.count)
    }

    @Test func preparedCopiesAreFullyHealed() throws {
        var hurt = pokemon("Charmander", level: 20)
        hurt.hp = 1; hurt.status = .poison
        for index in hurt.moves.indices { hurt.moves[index].pp = 0 }
        let prepared = try #require(LinkBattleParty.prepared([hurt], rule: .single)).first.unsafelyUnwrapped
        #expect(prepared.hp == prepared.maxHP && prepared.status == nil)
        #expect(prepared.moves.allSatisfy { $0.pp == $0.maxPP })
        #expect(prepared.temporaryBattleForm == nil && prepared.battleSubstitute == nil)
    }

    @Test func flatLowersOnlyAboveFifty() throws {
        let high = pokemon("Charizard", level: 60), low = pokemon("Pidgey", level: 30), exact = pokemon("Rattata", level: 50)
        let flat = try #require(LinkBattleParty.prepared([high, low, exact], rule: .flat))
        #expect(flat.map(\.progression.profile.level) == [50, 30, 50])
        #expect(flat[0].maxHP == flat[0].serverStats?.values.first && flat[0].maxHP < high.maxHP)
        #expect(flat[0].hp == flat[0].maxHP)
        let single = try #require(LinkBattleParty.prepared([high], rule: .single))
        #expect(single[0].progression.profile.level == 60 && single[0].maxHP == high.maxHP)
    }

    @Test func flatKeepsAMoveLearnedAfterFifty() throws {
        let late = try #require(KantoSpecies.catalog.lazy.compactMap { species -> (GamePokemon, Int)? in
            let lineage = PokemonLegality.lineage(of: species.dexNumber)
            guard let id = PokemonLegality.levelUpMoves(lineage: lineage, level: 60)
                .subtracting(PokemonLegality.levelUpMoves(lineage: lineage, level: 50))
                .subtracting(PokemonLegality.machineMoves(lineage: lineage)).first else { return nil }
            return (self.pokemon(species.name, level: 60), id)
        }.first)
        var pet = late.0
        var move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == late.1 })
        move.applyLocalSupport()
        pet.moves = Array(pet.moves.filter { $0.moveId != move.moveId }.prefix(3)) + [move]
        #expect(PokemonLegality.verified(pet) != nil)
        let flat = try #require(LinkBattleParty.prepared([pet], rule: .flat))
        #expect(flat[0].progression.profile.level == 50)
        #expect(flat[0].moves.map(\.moveId) == pet.moves.map(\.moveId))
    }

    @Test func anIllegalPokemonRejectsTheWholeParty() {
        var forged = pokemon("Pidgey", level: 10)
        forged.moves[0].pp = forged.moves[0].maxPP + 5
        #expect(LinkBattleParty.prepared([pokemon("Rattata", level: 10), forged], rule: .single) == nil)
        #expect(LinkBattleParty.prepared([], rule: .single) == nil)
    }

    @Test func preparingTwiceGivesTheSameParty() throws {
        let party = [pokemon("Charizard", level: 60), pokemon("Pidgey", level: 30, seed: 9)]
        #expect(LinkBattleParty.prepared(party, rule: .flat) == LinkBattleParty.prepared(party, rule: .flat))
    }

    @Test func theSaveIsNotChanged() throws {
        var hurt = pokemon("Charizard", level: 60)
        hurt.hp = 3; hurt.status = .burn
        let party = [hurt]
        let before = party
        _ = LinkBattleParty.prepared(party, rule: .flat)
        #expect(party == before)
        var game = adventure()
        game.pokemon[0].hp = 1
        let saved = game
        _ = LinkBattleParty.prepared(game.pokemon, rule: .flat)
        #expect(game == saved)
    }
}
