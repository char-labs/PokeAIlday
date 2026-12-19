import Foundation
@testable import PetDomain
import Testing

/// Johto stage 6 Task 5 (plan 2026-12-19): Hoothoot and Sneasel ×2 and Ledyba ×½ at night (`PetProgression.isNight`,
/// 20:00–03:59 Mac local time, as Eevee's evolution); the reverse by day. Tier odds do not move.
struct JohtoDayNightTests {
    private func weight(_ dex: Int, night: Bool?) -> Int? {
        LocalBattleCatalog.encounterSpecies(johto: true, night: night).first { $0.dexNumber == dex }?.weight
    }

    @Test func onlyTheThreeWeightsMove() {
        #expect(weight(163, night: true) == 200 && weight(215, night: true) == 80 && weight(165, night: true) == 50)
        #expect(weight(163, night: false) == 50 && weight(215, night: false) == 20 && weight(165, night: false) == 200)
        let plain = LocalBattleCatalog.encounterSpecies(johto: true)
        for night in [true, false] {
            let timed = LocalBattleCatalog.encounterSpecies(johto: true, night: night)
            #expect(timed.map(\.dexNumber) == plain.map(\.dexNumber) && timed.map(\.category) == plain.map(\.category))
            #expect(zip(timed, plain).filter { $0.weight != $1.weight }.map(\.0.dexNumber).sorted() == [163, 165, 215])
        }
        #expect(LocalBattleCatalog.encounterSpecies(johto: false, night: true).map(\.weight) == LocalBattleCatalog.encounters.species.map(\.weight))
    }

    /// The extra-rare cap (`docs/domain/local-single-player.md`) holds with both time tables, every window and lead.
    @Test(arguments: [true, false], JohtoEncounterRates.leads)
    func theCapHoldsDayAndNight(night: Bool, lead: String?) throws {
        var failures: [String] = []
        for top in stride(from: 2, through: 100, by: 7) {
            var game = try JohtoEncounterRates.game(windowTop: top, lead: lead)
            for badges in 1...8 {
                game.applyGymBattleResult(.init(badge: GymBadge.allCases[badges - 1], outcome: .victory))
                guard badges >= 5 else { continue }
                let draws = game.localDrawShares(johto: true, night: night)
                let final = game.localWildShares(acceptance: game.localExtraRareAcceptance(johto: true, night: night), johto: true,
                                                 draws: draws, night: night).all
                guard let floor = final.filter({ ["C", "U", "R"].contains(LocalWildEvolution.category(of: $0.key) ?? "") }).values.min() else { continue }
                for (dex, share) in final where LocalWildEvolution.category(of: dex) == "E" && share > max(floor, draws[dex] ?? 0) + 1e-12 {
                    failures.append("badges \(badges) top \(top) #\(dex)")
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(20))")
    }

    @Test func hoothootComesMoreOftenAtNight() throws {
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        func hoothoots(hour: Int) throws -> Int {
            let now = try #require(Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()))
            return (0..<3_000).filter { seed in
                var copy = game
                copy.encounterXP = TrainerGame.localEncounterCredits
                return copy.createLocalEncounter(now: now, seed: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15, johto: true)
                    && copy.pendingEncounter?.pokemon.name == "Hoothoot"
            }.count
        }
        let night = try hoothoots(hour: 22), day = try hoothoots(hour: 12)
        #expect(Double(night) > 2.5 * Double(day), "night \(night) day \(day)")
    }
}
