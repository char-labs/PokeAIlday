import Foundation
import Testing
@testable import PetDomain

/// Johto stage 5 Task 3 (docs/plans/2026-12-18-johto-stage5-opponents.md).
struct JohtoGymTests {
    private let calendar = Calendar.current

    /// 2026-11-28 is a Saturday.
    private func date(day: Int = 28, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    private func game(kanto: Int = 8, johto: Int = 0) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7)
        game.earnedGymBadges = GymBadge.allCases.prefix(kanto).map { .init(badge: $0, earnedAt: .distantPast) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(johto).map { .init(badge: $0, earnedAt: .distantPast) }
        return game
    }

    /// Extreme Speed by default; Morty's Ghosts need another move.
    private func giveStrongLead(_ game: inout TrainerGame, move: Int = 245) throws {
        var lead = GamePokemon(species: "Mewtwo", level: 100), random = LocalBattleRandom(state: 1)
        lead.refreshLocalStats(random: &random)
        lead.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        _ = lead.moves[0].applyPPUp()
        game.pokemon = [lead]; game.activeID = lead.id
    }

    private func knockOut(_ game: inout TrainerGame, now: Date) throws {
        var battle = try #require(game.battle)
        battle.wild.hp = 1
        for index in battle.gym!.remainingOpponents.indices { battle.gym?.remainingOpponents[index].hp = 1 }
        game.battle = battle
        for _ in 0..<8 where game.battle != nil { game.performLocalCommand(.strike(slot: 0), now: now) }
        #expect(game.battle == nil)
    }

    @Test func gymsOpenOneAtATimeAfterTheEighthKantoBadge() {
        #expect(game(kanto: 7).nextJohtoGym(johto: true) == nil)
        #expect(game().nextJohtoGym(johto: false) == nil)
        var online = game()
        online.serverAuthority = true
        #expect(online.nextJohtoGym(johto: true) == nil)
        #expect(game().nextJohtoGym(johto: true) == .zephyr)
        #expect(game(johto: 4).nextJohtoGym(johto: true) == .storm)
        #expect(game(johto: 8).nextJohtoGym(johto: true) == nil)
        // A later leader does not start out of order.
        var skip = game()
        skip.performLocalCommand(.startJohtoGym(.hive), now: date(hour: 12), seed: 1)
        #expect(skip.battle == nil)
    }

    /// Spec 2026-12-17-johto-generation item 5: levels 50–65 in gym order (+3, user decisions 2026-12-20), and the confirmed species.
    @Test func firstPartiesMatchTheSpecTable() {
        func names(_ badge: JohtoGymBadge) -> [String] { JohtoGym.firstMembers(for: badge).map(\.species) }
        #expect(names(.zephyr) == ["Pidgeotto", "Noctowl", "Dodrio", "Pidgeot"])
        #expect(names(.rising) == ["Dragonair", "Gyarados", "Aerodactyl", "Charizard", "Dragonite", "Kingdra"])
        let levels = JohtoGymBadge.allCases.flatMap { JohtoGym.firstMembers(for: $0).map(\.level) }
        #expect(levels.min() == 50 && levels.max() == 65)
        let aces = JohtoGymBadge.allCases.map { JohtoGym.firstMembers(for: $0).map(\.level).max()! }
        #expect(aces == aces.sorted())
        for badge in JohtoGymBadge.allCases {
            var random = LocalBattleRandom(state: 1)
            let party = JohtoGym.firstParty(for: badge, random: &random)
            #expect(party.allSatisfy { $0.moves.count == 4 && $0.moves.allSatisfy { $0.supported != false } })
            #expect(party.allSatisfy { $0.serverStats?.nature == "hardy" })
        }
        #expect(JohtoGym.prize(for: .zephyr) == 53 * 4 * 30 && JohtoGym.prize(for: .rising) == 65 * 4 * 30)
    }

    /// pret trainers 712–719 with the replacements approved 2026-12-18.
    @Test func rematchPartiesKeepTheOriginalSlotsWithApprovedReplacements() {
        func names(_ badge: JohtoGymBadge) -> [String] { JohtoGym.rematchMembers(for: badge).map(\.species) }
        #expect(names(.zephyr) == ["Dodrio", "Noctowl", "Fearow", "Murkrow", "Pidgeotto", "Pidgeot"])
        #expect(names(.glacier) == ["Jynx", "Dewgong", "Cloyster", "Sneasel", "Lapras", "Piloswine"])
        #expect(names(.rising) == ["Gyarados", "Dragonair", "Aerodactyl", "Kingdra", "Charizard", "Dragonite"])
        #expect(JohtoGym.rematchMembers(for: .mineral).map(\.level) == [55, 59, 55, 53, 55, 65])
        for badge in JohtoGymBadge.allCases {
            var random = LocalBattleRandom(state: 1)
            let party = JohtoGym.rematchParty(for: badge, random: &random)
            #expect(party.count == 6)
            #expect(party.allSatisfy { $0.moves.count == 4 && $0.moves.allSatisfy { $0.supported != false } })
            #expect(party.allSatisfy { $0.heldItem.map { ["sitrus-berry", "lum-berry", "flame-orb", "toxic-orb"].contains($0) } ?? true })
        }
        var random = LocalBattleRandom(state: 1)
        let clair = JohtoGym.rematchParty(for: .rising, random: &random)
        #expect(clair.map { $0.serverStats?.nature } == ["hardy", "timid", "mild", "brave", "impish", "bold"])
        #expect(clair[5].heldItem == "sitrus-berry" && clair[0].heldItem == nil)
    }

    @Test func rematchScheduleFollowsThePlanTable() {
        // Falkner shares Saturday evening with Brock; Clair is Friday evening.
        #expect(JohtoGym.isOpen(.zephyr, at: date(hour: 18)) && GymRematch.isOpen(.boulder, at: date(hour: 18)))
        #expect(!JohtoGym.isOpen(.zephyr, at: date(hour: 17)))
        #expect(JohtoGym.isOpen(.rising, at: date(day: 27, hour: 20)))
        #expect(JohtoGym.isOpen(.glacier, at: date(day: 29, hour: 12)))
        let slots = JohtoGymBadge.allCases.map { "\(JohtoGym.schedule(for: $0).weekday)-\(JohtoGym.schedule(for: $0).slot.rawValue)" }
        #expect(Set(slots).count == 8)
    }

    @Test func winningSavesAJohtoBadgeAndTheKantoRulesStayTheSame() throws {
        let now = date(hour: 12)
        var game = game()
        try giveStrongLead(&game)
        let money = game.money, kanto = game.earnedGymBadges, tier = game.gymBadgeTier
        game.performLocalCommand(.startJohtoGym(.zephyr), now: now, seed: 1)
        #expect(game.battle?.gym?.johtoBadge == .zephyr && game.battle?.gym?.badge == nil)
        try knockOut(&game, now: now)
        #expect(game.earnedJohtoBadges.map(\.badge) == [.zephyr])
        #expect(game.money == money + JohtoGym.prize(for: .zephyr))
        #expect(game.earnedGymBadges == kanto && game.gymBadgeTier == tier)
        #expect(game.rematchUnlocked && game.nextJohtoGym(johto: true) == .hive)
        #expect(game.revealedSpecialTrainers == [.green])
        #expect(game.inventory.quantity(of: .tm40) == 1) // Falkner: Aerial Ace in place of TM51 Roost

        // Morty gives TM30.
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(3).map { .init(badge: $0, earnedAt: .distantPast) }
        try giveStrongLead(&game, move: 94)
        game.performLocalCommand(.startJohtoGym(.fog), now: now, seed: 1)
        try knockOut(&game, now: now)
        #expect(game.inventory.quantity(of: .tm30) == 1)

        // The badge survives a save round trip, which marks the save as Johto data.
        let data = try JSONEncoder().encode(game)
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: data)
        #expect(decoded.earnedJohtoBadges.map(\.badge) == [.zephyr, .hive, .plain, .fog])
        #expect(decoded.holdsJohtoData)
    }

    @Test func rematchOpensAfterTheEighthJohtoBadgeAndPaysOnlyThePrize() throws {
        let saturdayNight = date(hour: 20)
        var seven = game(johto: 7)
        #expect(!seven.canRematch(JohtoGymBadge.zephyr, at: saturdayNight, johto: true))
        seven.performLocalCommand(.rematchJohtoGym(.zephyr), now: saturdayNight, seed: 1)
        #expect(seven.battle == nil)

        var game = game(johto: 8)
        try giveStrongLead(&game)
        let money = game.money, inventory = game.inventory
        game.performLocalCommand(.rematchJohtoGym(.zephyr), now: saturdayNight, seed: 1)
        #expect(game.battle?.gym?.rulesVersion == JohtoGym.rematchRulesVersion && game.battle?.gym?.opponentCount == 6)
        try knockOut(&game, now: saturdayNight)
        #expect(game.money == money + JohtoGym.rematchPrize(for: .zephyr))
        #expect(game.inventory == inventory && game.earnedJohtoBadges.count == 8)
        // One win per window, on its own: Brock shares Falkner's Saturday evening.
        #expect(!game.canRematch(JohtoGymBadge.zephyr, at: saturdayNight, johto: true))
        #expect(game.canRematch(GymBadge.boulder, at: saturdayNight))
        #expect(game.canRematch(JohtoGymBadge.zephyr, at: saturdayNight.addingTimeInterval(7 * 86_400), johto: true))
    }

    /// Every leader gives a TM: the original's when the app has it, otherwise the user-approved one (2026-12-20).
    @Test func everyLeaderGivesATechnicalMachine() {
        let machines = JohtoGymBadge.allCases.map(JohtoGym.technicalMachine(for:))
        #expect(machines == [.tm40, .tm81, .tm68, .tm30, .tm31, .tm23, .tm13, .tm59])
        let kanto = GymBadge.allCases.map(LocalGymPrizePolicy.technicalMachine(for:))
        #expect(Set(machines).count == 8 && Set(machines).isDisjoint(with: kanto))
    }

    /// Saves that beat Falkner, Bugsy, Whitney, Chuck or Pryce before they gave a TM get each one once, on load.
    @Test func earlierWinsGetTheNewMachinesOnceOnLoad() throws {
        let old = game(johto: 5) // Falkner to Chuck
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "hasReceivedJohtoGymMachines")
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        for item in [InventoryItem.tm40, .tm81, .tm68, .tm31] { #expect(loaded.inventory.quantity(of: item) == 1) }
        #expect(loaded.inventory.quantity(of: .tm30) == 0 && loaded.inventory.quantity(of: .tm13) == 0)
        let again = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(loaded))
        #expect(again.inventory.quantity(of: .tm40) == 1)
        // A new adventure's later wins are not paid twice.
        let fresh = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game(johto: 5)))
        #expect(fresh.inventory.quantity(of: .tm40) == 0)
    }
}
