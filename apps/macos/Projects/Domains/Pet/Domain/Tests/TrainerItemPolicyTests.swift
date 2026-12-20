import Foundation
import Testing
@testable import PetDomain

/// User decisions 2026-12-20: Johto leaders, Silver, the Elite Four, Lance and Red have 6V parties, Full Restores
/// and the original held items (trainers.json at pret/pokeheartgold e1d5a46) with a Sitrus Berry on an ace left empty.
struct TrainerItemPolicyTests {
    private func ivs(_ party: [GamePokemon]) -> Set<Int> { Set(party.flatMap { $0.serverStats?.ivs ?? [] }) }

    @Test func thePartiesAreSixV() {
        var random = LocalBattleRandom(state: 1)
        for badge in JohtoGymBadge.allCases {
            #expect(ivs(JohtoGym.firstParty(for: badge, random: &random)) == [31])
            #expect(ivs(JohtoGym.rematchParty(for: badge, random: &random)) == [31])
        }
        for boss in [JohtoBoss.will, .koga, .bruno, .karen, .lance] {
            #expect(ivs(JohtoGym.party(JohtoBoss.eliteParty(boss), random: &random)) == [31])
        }
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7, johto: true)
        #expect(ivs(game.johtoBossParty(.silver, random: &random).party) == [31])
        #expect(ivs(SpecialTrainer.red.party(random: &random)) == [31])
        #expect(ivs(SpecialTrainer.green.party(random: &random)) == [30]) // Not in the decision.
    }

    /// trainers.json 20–35: the leader's original holder, Lum Berry for Whitney; Falkner's ace gets a Sitrus Berry.
    @Test func firstBattleAcesHoldTheOriginalBerry() {
        var random = LocalBattleRandom(state: 1)
        func held(_ badge: JohtoGymBadge) -> [String: String] {
            Dictionary(JohtoGym.firstParty(for: badge, random: &random).compactMap { pet in
                pet.heldItem.map { (pet.progression.profile.speciesName, $0) } }, uniquingKeysWith: { a, _ in a })
        }
        #expect(held(.zephyr) == ["Pidgeot": "sitrus-berry"])
        #expect(held(.hive) == ["Scyther": "sitrus-berry"])
        #expect(held(.plain) == ["Miltank": "lum-berry"])
        #expect(held(.fog) == ["Gengar": "sitrus-berry"])
        #expect(held(.storm) == ["Poliwrath": "sitrus-berry"])
        #expect(held(.mineral) == ["Steelix": "sitrus-berry"])
        #expect(held(.glacier) == ["Piloswine": "sitrus-berry"])
        #expect(held(.rising) == ["Kingdra": "sitrus-berry"])
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7, johto: true)
        #expect(game.johtoBossParty(.silver, random: &random).party.last?.heldItem == "sitrus-berry")
    }

    /// Full Restores only: two for a Johto leader's first battle in place of the original potions (user decision
    /// 2026-12-20), three for a rematch, four for Red; the Elite Four, Lance and Silver keep their own count.
    @Test func trainersCarryFullRestores() {
        func count(_ id: String, _ rules: String = "kanto-gym-v1", _ given: Int = 0) -> Int {
            TrainerGame.trainerItemCount(gymID: id, rulesVersion: rules, count: given)
        }
        for badge in JohtoGymBadge.allCases {
            #expect(count(badge.rawValue, JohtoGym.rulesVersion) == 2)
            #expect(count(badge.rawValue, JohtoGym.rematchRulesVersion) == 3)
        }
        #expect(count("red") == 4 && count("will", "kanto-gym-v1", 2) == 2 && count("boulder") == 0 && count("green") == 0)
    }

    /// ov10_022206B0: below a quarter HP only; flags left from another trainer's battle are ignored.
    @Test func aLeaderUsesFullRestoreBelowAQuarterHP() {
        var foe = GamePokemon(species: "Miltank", level: 56), random = LocalBattleRandom(state: 1)
        foe.refreshLocalStats(random: &random)
        var battle = BattleState(wild: foe, log: "")
        battle.gym = GymChallenge(gymId: "plain", rulesVersion: JohtoGym.rulesVersion, remainingOpponents: [foe], opponentCount: 2)
        battle.wild.hp = battle.wild.maxHP / 4
        #expect(TrainerGame.opponentItemSlot(in: battle, items: [true, true]) == nil)
        battle.wild.hp = battle.wild.maxHP / 4 - 1
        #expect(TrainerGame.opponentItemSlot(in: battle, items: [true, true]) == 0)
        #expect(TrainerGame.opponentItemSlot(in: battle, items: [true, true, true, true]) == nil) // Lance's, not Whitney's
        battle.gym = GymChallenge(gymId: "trainer-youngster", remainingOpponents: [foe], opponentCount: 2)
        #expect(TrainerGame.opponentItemSlot(in: battle, items: [true]) == nil)
    }

    @Test func aLeaderUsesAFullRestoreInPlaceOfItsMove() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7)
        game.earnedGymBadges = GymBadge.allCases.map { .init(badge: $0, earnedAt: .distantPast) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(3).map { .init(badge: $0, earnedAt: .distantPast) }
        var lead = GamePokemon(species: "Mewtwo", level: 100), random = LocalBattleRandom(state: 1)
        lead.refreshLocalStats(random: &random)
        lead.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 94 })]
        game.pokemon = [lead]; game.activeID = lead.id
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))!
        game.performLocalCommand(.startJohtoGym(.fog), now: now, seed: 1)
        #expect(game.bossTrainerItems == [true, true])
        var battle = try #require(game.battle)
        battle.wild.hp = 1
        // The switch check comes first; with no one left to switch to, the AI turns to its items.
        battle.gym?.remainingOpponents = []
        game.battle = battle
        var messages: [String] = []
        game.performLocalCommand(.strike(slot: 0), now: now, seed: 1) { messages.append($0.message) }
        #expect(messages.first == L10n.t("{trainer|은/는} {item|을/를} 사용했다!",
                                         ["trainer": JohtoGymBadge.fog.leaderName, "item": InventoryItem.fullRestore.displayName]))
        #expect(game.bossTrainerItems == [false, true])
    }
}
