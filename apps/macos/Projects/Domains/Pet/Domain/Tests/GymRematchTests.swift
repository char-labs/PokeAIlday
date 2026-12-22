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

    /// Johto stage 5 Task 2 (docs/plans/2026-12-18-johto-stage5-opponents.md): trainers 721/723/725/726 at pret e1d5a46
    /// and Elite Four Koga 247 for Koga. Off, the Kanto replacements stay.
    @Test func johtoRestoresTheOriginalSecondGenerationSlots() {
        func names(_ badge: GymBadge, _ johto: Bool) -> [String] { GymRematch.members(for: badge, johto: johto).map(\.species) }
        #expect(names(.cascade, true) == ["Starmie", "Quagsire", "Lapras", "Lanturn", "Seaking", "Gyarados"])
        #expect(names(.rainbow, true) == ["Exeggutor", "Jumpluff", "Victreebel", "Bellossom", "Tangela", "Venusaur"])
        #expect(names(.marsh, true) == ["Alakazam", "Espeon", "Mr. Mime", "Jynx", "Wobbuffet", "Exeggutor"])
        #expect(names(.volcano, true) == ["Ninetales", "Arcanine", "Rapidash", "Magcargo", "Houndoom", "Magmar"])
        #expect(names(.soul, true) == ["Ariados", "Venomoth", "Forretress", "Muk", "Crobat", "Weezing"])
        #expect(names(.cascade, false) == ["Starmie", "Golduck", "Lapras", "Cloyster", "Seaking", "Gyarados"])
        #expect(names(.soul, false) == ["Arbok", "Venomoth", "Tentacruel", "Muk", "Golbat", "Weezing"])
        for badge in [GymBadge.boulder, .thunder, .earth] { #expect(names(badge, true) == names(badge, false)) }
        // Levels and the prize keep their slots.
        for badge in GymBadge.allCases {
            #expect(GymRematch.members(for: badge, johto: true).map(\.level) == GymRematch.members(for: badge, johto: false).map(\.level))
        }
        var random = LocalBattleRandom(state: 1)
        let sabrina = GymRematch.party(for: .marsh, johto: true, random: &random)
        // trainer_data.c personality recomputed with Espeon and Wobbuffet; Wobbuffet keeps Counter, Mirror Coat, Destiny Bond, Encore.
        #expect(sabrina.map { $0.serverStats?.nature } == ["bold", "careful", "rash", "rash", "relaxed", "docile"])
        #expect(sabrina[4].moves.map(\.moveId) == [68, 243, 194, 227])
        random = LocalBattleRandom(state: 1)
        let koga = GymRematch.party(for: .soul, johto: true, random: &random)
        #expect(koga[4].moves.map(\.moveId) == [104, 98, 17, 305])
        #expect(koga.allSatisfy { $0.moves.count == 4 && $0.moves.allSatisfy { $0.supported != false } })
    }

    @Test func everyRematchPartyIsSixKantoPokemonWithSupportedMoves() {
        for badge in GymBadge.allCases {
            var random = LocalBattleRandom(state: 1)
            let party = GymRematch.party(for: badge, johto: false, random: &random)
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
        // One win per window (2026-12-22 user decision; HGSS does not limit it), kept across a relaunch.
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(!game.canRematch(.boulder, at: date(hour: 23, minute: 59)))
        game.performLocalCommand(.rematchGym(.boulder), now: date(hour: 21), seed: 2)
        #expect(game.battle == nil)
        // Another leader and next Saturday stay open.
        #expect(game.canRematch(.rainbow, at: date(day: 29, hour: 12)))
        #expect(game.canRematch(.boulder, at: date(day: 35, hour: 18)))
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
        #expect(game.canRematch(.boulder, at: saturdayNight)) // Only a win closes the window.
    }
}

