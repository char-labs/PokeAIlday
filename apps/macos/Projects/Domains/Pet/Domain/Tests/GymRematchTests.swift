import Foundation
import Testing
@testable import PetDomain

struct GymRematchTests {
    private let calendar = Calendar.current

    /// 2026-11-28 is a Saturday; `day` 29 is Sunday.
    private func date(day: Int = 28, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func game(badges: Int = 8) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7)
        game.earnedGymBadges = GymBadge.allCases.prefix(badges).map { .init(badge: $0, earnedAt: .distantPast) }
        return game
    }

    @Test func scheduleCoversEveryWeekdayWithTwoSlotsAndNoClash() {
        let schedules = GymBadge.allCases.map(GymRematch.schedule(for:))
        #expect(Set(schedules.map(\.weekday)) == Set(1...7))
        #expect(Set(schedules.map { "\($0.weekday)-\($0.slot.rawValue)" }).count == GymBadge.allCases.count)
        #expect(calendar.component(.weekday, from: date(hour: 12)) == 7)
        // Brock: Saturday 18:00–23:59.
        #expect(!GymRematch.isOpen(.boulder, at: date(hour: 17, minute: 59)))
        #expect(GymRematch.isOpen(.boulder, at: date(hour: 18)))
        #expect(GymRematch.isOpen(.boulder, at: date(hour: 23, minute: 59)))
        #expect(!GymRematch.isOpen(.boulder, at: date(day: 29, hour: 0)))
        // Erika: Sunday 12:00–17:59; Sabrina takes Sunday evening.
        #expect(GymRematch.isOpen(.rainbow, at: date(day: 29, hour: 12)) && !GymRematch.isOpen(.rainbow, at: date(day: 29, hour: 11, minute: 59)))
        #expect(GymRematch.isOpen(.marsh, at: date(day: 29, hour: 18)) && !GymRematch.isOpen(.rainbow, at: date(day: 29, hour: 18)))
    }

    @Test func everyRematchPartyIsSixKantoPokemonWithSupportedMoves() {
        for badge in GymBadge.allCases {
            var random = LocalBattleRandom(state: 1)
            let party = GymRematch.party(for: badge, random: &random)
            #expect(party.count == 6)
            for pet in party {
                #expect(KantoSpecies.species(named: pet.name) != nil)
                #expect(pet.moves.count == 4 && pet.moves.allSatisfy { $0.supported != false })
            }
        }
        // trainer_data.c personality for trainer 720: the sticky second-ability override reaches Golem's party mates.
        var random = LocalBattleRandom(state: 1)
        let brock = GymRematch.party(for: .boulder, random: &random)
        #expect(brock.map(\.progression.profile.level) == [55, 54, 56, 61, 55, 57])
        #expect(brock.map { $0.serverStats?.nature } == ["adamant", "mild", "docile", "bashful", "mild", "serious"])
        #expect(GymRematch.prize(for: .boulder) == 57 * 4 * 30 && GymRematch.prize(for: .earth) == 63 * 4 * 45)
    }

    @Test func rematchOpensAfterTheEighthBadgeOnScheduleAndPaysOnlyThePrize() throws {
        let saturdayNight = date(hour: 20)
        var seven = game(badges: 7)
        #expect(!seven.rematchUnlocked && !seven.canRematch(.boulder, at: saturdayNight))
        seven.performLocalCommand(.rematchGym(.boulder), now: saturdayNight, seed: 1)
        #expect(seven.battle == nil)

        var game = game()
        var online = game
        online.serverAuthority = true
        #expect(!online.canRematch(.boulder, at: saturdayNight))
        game.performLocalCommand(.rematchGym(.boulder), now: date(hour: 12), seed: 1)
        #expect(game.battle == nil)
        game.performLocalCommand(.rematchGym(.cascade), now: saturdayNight, seed: 1)
        #expect(game.battle == nil)

        var lead = GamePokemon(species: "Mewtwo", level: 100), random = LocalBattleRandom(state: 1)
        lead.refreshLocalStats(random: &random)
        lead.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 245 })]
        _ = lead.moves[0].applyPPUp()
        game.pokemon = [lead]; game.activeID = lead.id
        let money = game.money, inventory = game.inventory
        game.performLocalCommand(.rematchGym(.boulder), now: saturdayNight, seed: 1)
        var battle = try #require(game.battle)
        #expect(battle.gym?.gymId == "boulder" && battle.gym?.rulesVersion == GymRematch.rulesVersion && battle.gym?.opponentCount == 6)
        battle.wild.hp = 1
        for index in 0..<5 { battle.gym?.remainingOpponents[index].hp = 1 }
        game.battle = battle
        for _ in 0..<6 { game.performLocalCommand(.strike(slot: 0), now: saturdayNight) }
        #expect(game.battle == nil)
        #expect(game.money == money + GymRematch.prize(for: .boulder))
        #expect(game.inventory == inventory && game.earnedGymBadges.count == 8)
        #expect(game.message.hasPrefix(L10n.t("{leaderName}에게 승리했다!\n상금으로 {prize}원을 손에 넣었다!", ["leaderName": GymBadge.boulder.leaderName, "prize": "\(GymRematch.prize(for: .boulder))"])))
        // The same slot allows another rematch, as HGSS does not limit it either.
        game.performLocalCommand(.rematchGym(.boulder), now: saturdayNight, seed: 2)
        #expect(game.battle != nil)
    }

    @Test func losingARematchKeepsTheMoney() throws {
        let saturdayNight = date(hour: 20)
        var game = game()
        game.money = 50_000
        game.pokemon[0].hp = 1
        game.performLocalCommand(.rematchGym(.boulder), now: saturdayNight, seed: 3)
        #expect(game.battle != nil)
        for _ in 0..<10 where game.battle != nil { game.performLocalCommand(.strike(slot: 0), now: saturdayNight, seed: 3) }
        #expect(game.battle == nil && game.money == 50_000)
        #expect(game.pokemon[0].hp == game.pokemon[0].maxHP)
    }
}

