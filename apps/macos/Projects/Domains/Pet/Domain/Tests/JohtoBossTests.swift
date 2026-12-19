import Foundation
import Testing
@testable import PetDomain

/// Johto stage 5 Task 4 (docs/plans/2026-12-18-johto-stage5-opponents.md).
struct JohtoBossTests {
    private let calendar = Calendar.current

    /// 2026-11-29 is a Sunday, 2026-11-30 a Monday.
    private func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func game(starter: String = "Squirtle", kanto: Int = 8, johto: Int = 8) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter(starter, seed: 7, johto: true)
        game.earnedGymBadges = GymBadge.allCases.prefix(kanto).map { .init(badge: $0, earnedAt: .distantPast) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(johto).map { .init(badge: $0, earnedAt: .distantPast) }
        return game
    }

    private func giveStrongLead(_ game: inout TrainerGame) throws {
        var lead = GamePokemon(species: "Mewtwo", level: 100), random = LocalBattleRandom(state: 1)
        lead.refreshLocalStats(random: &random)
        lead.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 245 })]
        _ = lead.moves[0].applyPPUp()
        game.pokemon = [lead]; game.activeID = lead.id
    }

    @Test func eliteFourOpensInOrderAndLanceAfterTheFour() {
        #expect(game(johto: 7).nextLeagueBoss(johto: true) == nil)
        #expect(game().nextLeagueBoss(johto: false) == nil)
        var game = game()
        #expect(game.nextLeagueBoss(johto: true) == .will)
        game.performLocalCommand(.startJohtoBoss(.koga), now: date(day: 29, hour: 12), seed: 1)
        #expect(game.battle == nil)
        game.defeatedSpecialTrainers = ["will", "koga", "bruno"]
        #expect(game.nextLeagueBoss(johto: true) == .karen)
        game.defeatedSpecialTrainers.append("karen")
        #expect(game.nextLeagueBoss(johto: true) == .lance)
        game.defeatedSpecialTrainers.append("lance")
        #expect(game.nextLeagueBoss(johto: true) == nil)
        // Green and Red keep their own Kanto rule.
        #expect(game.revealedSpecialTrainers == [.green])
    }

    /// Spec item 6 table: levels 58–64 for the four, 68–75 for Lance, in the original send-out order.
    @Test func leaguePartiesMatchTheSpecTable() {
        for boss in JohtoBoss.league {
            var random = LocalBattleRandom(state: 1)
            let party = JohtoGym.party(JohtoBoss.eliteParty(boss), random: &random)
            #expect(party.allSatisfy { $0.moves.count == 4 && $0.moves.allSatisfy { $0.supported != false } })
        }
        let levels = JohtoBoss.league.dropLast().flatMap { JohtoBoss.eliteParty($0).map(\.level) }
        #expect(levels.min() == 58 && levels.max() == 64)
        #expect(JohtoBoss.eliteParty(.lance).map(\.species) == ["Gyarados", "Dragonite", "Dragonite", "Aerodactyl", "Charizard", "Dragonite"])
        #expect(JohtoBoss.eliteParty(.lance).map(\.level) == [68, 72, 72, 70, 70, 75])
        #expect(JohtoBoss.eliteParty(.will).first?.ivs == 30)
    }

    /// ov10_022206B0: below a quarter HP; a later slot only while usable Pokémon ≤ items − slot.
    @Test func fullRestoreFollowsTheOriginalSlotRule() {
        var foe = GamePokemon(species: "Xatu", level: 60), random = LocalBattleRandom(state: 1)
        foe.refreshLocalStats(random: &random)
        var battle = BattleState(wild: foe, log: "")
        battle.gym = GymChallenge(gymId: "will", remainingOpponents: [foe, foe, foe], opponentCount: 4)
        var items: [Bool]? = [true, true]
        battle.wild.hp = battle.wild.maxHP / 4
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == nil)
        battle.wild.hp = battle.wild.maxHP / 4 - 1
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == 0)
        items = [false, true]
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == nil)
        for index in 0..<3 { battle.gym?.remainingOpponents[index].hp = 0 }
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == 1)
        // Lance: the second at three usable, the third at two, the fourth at one.
        items = [false, true, true, true]
        battle.gym?.remainingOpponents[0].hp = 1; battle.gym?.remainingOpponents[1].hp = 1
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == 1)
        items = [false, false, true, true]
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == nil)
        battle.gym?.remainingOpponents[1].hp = 0
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == 2)
        battle.wild.hp = 0
        #expect(TrainerGame.opponentFullRestoreSlot(in: battle, items: items) == nil)
    }

    @Test func theEliteFourUsesAFullRestoreInPlaceOfItsMove() throws {
        let now = date(day: 29, hour: 12)
        var game = game()
        try giveStrongLead(&game)
        game.performLocalCommand(.startJohtoBoss(.will), now: now, seed: 1)
        var battle = try #require(game.battle)
        #expect(game.bossTrainerItems == [true, true])
        battle.wild.hp = 1
        game.battle = battle
        var messages: [String] = []
        game.performLocalCommand(.strike(slot: 0), now: now, seed: 1) { messages.append($0.message) }
        #expect(messages.first == L10n.t("{trainer|은/는} {item|을/를} 사용했다!", ["trainer": "\(JohtoBoss.will.className) \(JohtoBoss.will.name)", "item": L10n.t("풀회복약")]))
        #expect(game.bossTrainerItems == [false, true])
    }

    @Test func winsPayTheOriginalFactorAndStayRecorded() throws {
        let now = date(day: 29, hour: 12)
        var game = game()
        try giveStrongLead(&game)
        let money = game.money
        game.performLocalCommand(.startJohtoBoss(.will), now: now, seed: 1)
        var battle = try #require(game.battle)
        game.bossTrainerItems = nil
        // The lead (Xatu Lv.58) faints last, as when the AI switched it out and back in. HGSS CalcPrizeMoney still uses
        // the last member of the trainer's party (Xatu Lv.62), like the badge case card.
        battle.gym?.remainingOpponents = []
        battle.wild.hp = 1
        game.battle = battle
        for _ in 0..<8 where game.battle != nil { game.performLocalCommand(.strike(slot: 0), now: now) }
        #expect(game.battle == nil)
        #expect(game.money - money == 62 * 4 * 30)
        #expect(game.money - money == game.johtoBossPrize(.will))
        #expect(game.hasDefeated(JohtoBoss.will) && game.nextLeagueBoss(johto: true) == .koga)
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(decoded.hasDefeated(JohtoBoss.will))
    }

    @Test func silverComesBackEveryMondayAtMidnight() throws {
        var game = game(kanto: 1, johto: 0)
        #expect(!self.game(kanto: 0, johto: 0).silverRevealed(johto: true))
        #expect(game.silverRevealed(johto: true) && game.canBattleSilver(at: date(day: 29, hour: 23), johto: true))
        game.performLocalCommand(.startJohtoBoss(.silver), now: date(day: 29, hour: 23), seed: 1)
        #expect(game.battle?.gym?.gymId == "silver")
        game.performLocalCommand(.forfeitGym, now: date(day: 29, hour: 23))
        #expect(game.battle == nil)
        // Losing still uses the week; it comes back at Monday 0:00 and survives a save.
        #expect(!game.canBattleSilver(at: date(day: 29, hour: 23, minute: 59), johto: true))
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(!decoded.canBattleSilver(at: date(day: 29, hour: 23, minute: 59), johto: true))
        #expect(decoded.canBattleSilver(at: date(day: 30, hour: 0), johto: true))
        #expect(decoded.nextSilverBattleAt(after: date(day: 29, hour: 23)) == date(day: 30, hour: 0))
        #expect(decoded.holdsJohtoData)
    }

    @Test func silverPartyFollowsBadgesAndTakesTheStarterStrongAgainstMine() {
        func party(_ starter: String, kanto: Int, johto: Int = 0) -> (names: [String], levels: [Int], items: Int) {
            var random = LocalBattleRandom(state: 1)
            let result = game(starter: starter, kanto: kanto, johto: johto).johtoBossParty(.silver, random: &random)
            return (result.party.map(\.name), result.party.map(\.progression.profile.level), result.items)
        }
        #expect(party("Squirtle", kanto: 1).names == ["Gastly", "Zubat", "Bayleef"])
        #expect(party("Totodile", kanto: 1).names.last == "Bayleef")
        #expect(party("Bulbasaur", kanto: 3).names.last == "Quilava" && party("Bulbasaur", kanto: 3).levels.max() == 22)
        #expect(party("Charmander", kanto: 4).names.last == "Feraligatr")
        #expect(party("Cyndaquil", kanto: 4).levels.max() == 32)
        #expect(party("Chikorita", kanto: 4).levels.max() == 34)
        #expect(party("Squirtle", kanto: 7).levels.max() == 40)
        #expect(party("Squirtle", kanto: 8).levels.max() == 50 && party("Squirtle", kanto: 8).items == 0)
        let last = party("Squirtle", kanto: 8, johto: 8)
        #expect(last.names.last == "Meganium" && last.levels.max() == 60 && last.items == 2)
    }
}
