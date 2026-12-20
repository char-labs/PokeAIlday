import Foundation
import Testing
@testable import PetDomain

/// Johto stage 6 Task 1 (docs/plans/2026-12-19-johto-stage6-expansion.md): the Lounge egg.
/// Original: pret/pokeheartgold `get_egg.c` (`SetEggStats` keeps the egg cycles in the friendship field, a hatched
/// Pokémon gets friendship 120), `trainer_memo.c` `FormatEggWatch` (the four Egg Watch lines).
struct JohtoEggTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func game(badges: Int = 3, party: Int = 1) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7, johto: true)
        game.earnedGymBadges = GymBadge.allCases.prefix(badges).map { .init(badge: $0, earnedAt: .distantPast) }
        for _ in 1..<party { game.pokemon.append(GamePokemon(species: "Rattata")) }
        return game
    }

    @Test func theEggComesFromTheThirdBadgeOneAtATime() {
        #expect(!game(badges: 2).canReceiveEgg(johto: true))
        #expect(!game().canReceiveEgg(johto: false))
        #expect(!game(party: 6).canReceiveEgg(johto: true))
        var game = game()
        #expect(game.canReceiveEgg(johto: true))
        let received = game.receiveEgg(seed: 1, now: now, johto: true)
        #expect(received)
        #expect(game.egg?.receivedAt == now)
        #expect(!game.canReceiveEgg(johto: true))
        let again = game.receiveEgg(seed: 2, now: now, johto: true)
        #expect(!again)
    }

    @Test func everyBabyCanComeFromTheEgg() {
        var drawn: Set<Int> = []
        for seed in 0..<200 as Range<UInt64> {
            var game = game()
            _ = game.receiveEgg(seed: seed, now: now, johto: true)
            drawn.insert(game.egg!.dexNumber)
        }
        #expect(drawn == LocalWildEncounterPolicy.babies)
    }

    /// App decision 2026-12-20 (was 3,000 on 2026-12-19): original egg cycles × 10,000 effective tokens (one wild encounter is 30,000).
    @Test func tokensCountTowardHatching() {
        #expect(GameEgg.cycles(of: 175) == 10 && GameEgg.cycles(of: 236) == 25)
        var game = game()
        _ = game.applyTokens(1_000, now: now)
        game.egg = GameEgg(dexNumber: 175, receivedAt: now)
        #expect(game.egg?.remainingTokens == 100_000)
        _ = game.applyTokens(1_000 + 99_999, now: now)
        #expect(game.egg?.isReadyToHatch == false)
        _ = game.applyTokens(1_000 + 110_000, now: now)
        #expect(game.egg?.remainingTokens == 0 && game.egg?.isReadyToHatch == true)
        #expect(GameEgg(dexNumber: 240, receivedAt: now).remainingTokens == 250_000)
    }

    /// `FormatEggWatch`: remaining cycles ≤ 5, ≤ 10, ≤ 40, more.
    @Test func theEggWatchFollowsTheRemainingCycles() {
        var egg = GameEgg(dexNumber: 240, receivedAt: now)
        #expect(egg.watch == .notClose) // 25 cycles
        egg.remainingTokens = 10 * GameEgg.tokensPerCycle
        #expect(egg.watch == .close)
        egg.remainingTokens = 5 * GameEgg.tokensPerCycle + 1 // still six cycles to go
        #expect(egg.watch == .close)
        egg.remainingTokens = 5 * GameEgg.tokensPerCycle
        #expect(egg.watch == .soon)
        #expect(GameEgg.Watch.long.line != GameEgg.Watch.soon.line)
    }

    @Test func hatchingGivesALevelOneBabyAndAsksForANickname() throws {
        var game = game()
        game.egg = GameEgg(dexNumber: 175, receivedAt: now)
        let early = game.hatchEgg(seed: 3)
        #expect(early == nil)
        game.egg?.remainingTokens = 0
        let hatched = game.hatchEgg(seed: 3)
        let baby = try #require(hatched)
        #expect(game.egg == nil)
        #expect(baby.name == "Togepi" && baby.progression.profile.level == 1)
        #expect(baby.progression.friendship == 120)
        #expect(baby.captureBall == .pokeBall && !baby.moves.isEmpty && baby.hp == baby.maxHP)
        #expect(game.pokemon.last?.id == baby.id && game.nicknameOfferID == baby.id)
        #expect(game.caughtSpecies.contains(175))
        // Another egg right away (user decision 2026-12-19).
        #expect(game.canReceiveEgg(johto: true))
    }

    /// The egg is kept apart from `pokemon`, so it never leads, battles or trades; it still takes a party slot.
    @Test func theEggTakesAPartySlot() {
        var game = game(party: 5)
        _ = game.receiveEgg(seed: 1, now: now, johto: true)
        #expect(game.partyRoom == 5)
        #expect(game.pokemon.allSatisfy { $0.id != game.egg?.id } && game.activeID == game.pokemon[0].id)
        let stored = GamePokemon(species: "Pidgey")
        game.storage.place(stored, box: 0, slot: 0, now: now)
        let withdrawn = game.withdraw(box: 0, slot: 0, now: now)
        #expect(withdrawn == .partyFull)
        #expect(game.pokemon.count == 5)
    }

    @Test func theEggIsSavedAndOlderSavesHaveNone() throws {
        var game = game()
        _ = game.receiveEgg(seed: 1, now: now, johto: true)
        game.egg?.remainingTokens = 12_345
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(decoded.egg == game.egg)
        #expect(game.holdsJohtoData)
        let without = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(self.game()))
        #expect(without.egg == nil)
        // Six Pokémon and an egg is more than a party.
        var crowded = self.game(party: 6)
        crowded.egg = GameEgg(dexNumber: 175, receivedAt: now)
        #expect(!LocalGameSaveStore.isLegal(crowded))
        #expect(LocalGameSaveStore.isLegal(game))
    }
}
