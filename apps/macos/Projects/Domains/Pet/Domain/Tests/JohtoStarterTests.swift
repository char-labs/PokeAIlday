import Foundation
import Testing
@testable import PetDomain

/// Johto stage 4 Task 4 (docs/plans/2026-12-18-johto-stage4-encounters.md): spec 2026-12-17-johto-generation section 2
/// and 2026-12-18-starter-briefcase-redesign acceptance 1, 5 and 6 at the domain level.
struct JohtoStarterTests {
    private func started(_ species: String, johto: Bool = true) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter(species, seed: 7, johto: johto)
        return game
    }

    private func beatRed(_ game: TrainerGame) -> TrainerGame {
        var game = game
        game.defeatedSpecialTrainers = [SpecialTrainer.green.rawValue, SpecialTrainer.red.rawValue]
        return game
    }

    private func roundTrip(_ game: TrainerGame) throws -> TrainerGame {
        try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
    }

    private func json(_ game: TrainerGame) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
    }

    @Test func sixStartersWithJohtoAndTheKantoThreeWithout() {
        #expect(StarterRegion.choosable(johto: true) == [.kanto, .johto])
        #expect(StarterRegion.choosable(johto: false) == [.kanto])
        #expect(StarterRegion.kanto.species == ["Bulbasaur", "Charmander", "Squirtle"])
        #expect(StarterRegion.johto.species == ["Chikorita", "Cyndaquil", "Totodile"])
        for region in StarterRegion.allCases {
            for species in region.species {
                let game = started(species)
                #expect(game.pokemon.map(\.name) == [species])
                #expect(game.pokemon[0].progression.profile.level == 5 && game.starterRegion == region)
                #expect(game.caughtSpecies == [game.pokemon[0].serverStats!.dexNumber])
            }
        }
        for species in StarterRegion.johto.species { #expect(started(species, johto: false).pokemon.isEmpty) }
        for species in StarterRegion.kanto.species {
            let game = started(species, johto: false)
            #expect(game.pokemon.map(\.name) == [species] && game.starterRegion == nil)
        }
    }

    @Test func theChosenRegionIsSavedAndTheSaveVersionFollowsJohtoData() throws {
        let johto = started("Totodile")
        #expect(try roundTrip(johto).starterRegion == .johto)
        #expect(try json(johto)["starterRegion"] as? String == "johto")
        #expect(LocalGameSaveStore.Snapshot(game: johto).schemaVersion == 3)
        let kanto = started("Squirtle")
        #expect(try roundTrip(kanto).starterRegion == .kanto)
        #expect(LocalGameSaveStore.Snapshot(game: kanto).schemaVersion == 2)
        // A region this app does not know (a later generation) does not stop the save from opening.
        var unknown = try json(kanto)
        unknown["starterRegion"] = "hoenn"
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: unknown))
        #expect(decoded.starterRegion == nil && decoded.pokemon.map(\.name) == ["Squirtle"])
    }

    @Test func theRewardWaitsForRedAndOffersTheOtherRegion() {
        #expect(started("Squirtle").pendingRedReward(johto: true) == nil)
        var green = started("Squirtle")
        green.defeatedSpecialTrainers = [SpecialTrainer.green.rawValue]
        #expect(green.pendingRedReward(johto: true) == nil)
        #expect(beatRed(started("Squirtle")).pendingRedReward(johto: true) == .johto)
        #expect(beatRed(started("Cyndaquil")).pendingRedReward(johto: true) == .kanto)
    }

    @Test func claimingGivesALevelFiveStarterOnceAndClearsTheReward() throws {
        var game = beatRed(started("Bulbasaur"))
        // Wrong region, an unknown name and a Kanto starter are refused and leave the reward pending.
        for species in ["Bulbasaur", "Charmander", "Pikachu", "Lugia"] {
            #expect(game.claimRedReward(species, seed: 1, johto: true) == .refused)
        }
        #expect(game.pendingRedReward(johto: true) == .johto && game.pokemon.count == 1)
        let location = game.claimRedReward("Cyndaquil", seed: 1, johto: true)
        #expect(location == .party(1))
        let reward = game.pokemon[1]
        #expect(reward.name == "Cyndaquil" && reward.progression.profile.level == 5 && !reward.isShiny)
        #expect(reward.serverStats?.catalogVersion == "local-v1" && reward.hp == reward.maxHP && !reward.moves.isEmpty)
        #expect(game.caughtSpecies.contains(155))
        #expect(game.pendingRedReward(johto: true) == nil)
        #expect(game.claimRedReward("Totodile", seed: 2, johto: true) == .refused && game.pokemon.count == 2)
        // Claimed stays claimed after saving, and the save now needs a Johto-aware app.
        let loaded = try roundTrip(game)
        #expect(loaded.pendingRedReward(johto: true) == nil && loaded.hasReceivedRedReward)
        #expect(LocalGameSaveStore.Snapshot(game: game).schemaVersion == 3)
    }

    @Test func aFullPartySendsTheRewardToThePC() {
        var game = beatRed(started("Chikorita"))
        game.pokemon += (0..<5).map { _ in GamePokemon(species: "Rattata") }
        #expect(game.claimRedReward("Squirtle", seed: 3, johto: true) == .box(0))
        #expect(game.pokemon.count == 6 && game.storage.boxes[0].slots[0]?.name == "Squirtle")
        #expect(game.caughtSpecies.contains(7) && game.pendingRedReward(johto: true) == nil)
    }

    /// "나중에 받기" changes nothing: the reward is offered again after the save is reopened.
    @Test func deferringKeepsTheRewardPendingAcrossASave() throws {
        let game = beatRed(started("Charmander"))
        let reopened = try roundTrip(game)
        #expect(reopened.pendingRedReward(johto: true) == .johto && !reopened.hasReceivedRedReward)
    }

    /// Saves from before this feature had no region and could only start with a Kanto Pokémon; Red already beaten.
    @Test func aSaveThatBeatRedBeforeTheFeatureGetsTheJohtoThreeOnce() throws {
        var legacy = try json(beatRed(started("Squirtle", johto: false)))
        #expect(legacy["starterRegion"] == nil && legacy["hasReceivedRedReward"] == nil)
        legacy["defeatedSpecialTrainers"] = ["green", "red"]
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(game.starterRegion == nil && game.pendingRedReward(johto: true) == .johto)
        #expect(game.claimRedReward("Charmander", seed: 4, johto: true) == .refused)
        #expect(game.claimRedReward("Chikorita", seed: 4, johto: true) == .party(1))
        #expect(game.pendingRedReward(johto: true) == nil)
    }

    @Test func withJohtoOffNoRewardIsOfferedAndTheSaveIsUnchanged() throws {
        let game = beatRed(started("Bulbasaur", johto: false))
        var copy = game
        #expect(copy.pendingRedReward(johto: false) == nil)
        #expect(copy.claimRedReward("Chikorita", seed: 5, johto: false) == .refused)
        #expect(copy.claimRedReward("Charmander", seed: 5, johto: false) == .refused)
        #expect(copy == game)
        let keys = try json(game).keys
        #expect(!keys.contains("starterRegion") && !keys.contains("hasReceivedRedReward"))
        #expect(LocalGameSaveStore.Snapshot(game: game).schemaVersion == 2)
    }

    @Test func noRewardForAnOnlineAdventure() {
        var online = beatRed(started("Bulbasaur"))
        online.serverAuthority = true
        #expect(online.pendingRedReward(johto: true) == nil)
        #expect(online.claimRedReward("Chikorita", seed: 6, johto: true) == .refused)
    }

    /// A full party and a full PC: nothing changes and the reward keeps waiting for room.
    @Test func noRoomLeavesTheGameUnchangedAndTheRewardPending() {
        var game = beatRed(started("Totodile"))
        game.pokemon += (0..<5).map { _ in GamePokemon(species: "Rattata") }
        for box in game.storage.boxes.indices {
            game.storage.boxes[box].slots = (0..<PokemonStorage.slotsPerBox).map { _ in GamePokemon(species: "Pidgey") }
        }
        let before = game
        #expect(game.claimRedReward("Bulbasaur", seed: 8, johto: true) == .noRoom)
        #expect(game == before && game.pendingRedReward(johto: true) == .kanto)
    }

    @Test func noRewardIsOfferedOrTakenDuringABattleAndItReturnsAfter() {
        var game = beatRed(started("Bulbasaur"))
        game.battle = BattleState(wild: GamePokemon(species: "Rattata"), log: "")
        let before = game
        #expect(game.pendingRedReward(johto: true) == nil)
        #expect(game.claimRedReward("Chikorita", seed: 9, johto: true) == .refused && game == before)
        game.battle = nil
        #expect(game.pendingRedReward(johto: true) == .johto)
        #expect(game.claimRedReward("Chikorita", seed: 9, johto: true) == .party(1))
    }
}
