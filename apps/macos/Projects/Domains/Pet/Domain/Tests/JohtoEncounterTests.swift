import Foundation
import Testing
@testable import PetDomain

/// Johto stage 4 Task 1 (docs/plans/2026-12-18-johto-stage4-encounters.md): spec 2026-12-17-johto-generation section 1.
struct JohtoEncounterTests {
    /// Captured from the encounter code before stage 4 (main 310f0192) with the same seeds, badges and party levels.
    @Test func turningJohtoOffKeepsTodaysEncounters() throws {
        let off = try JohtoEncounterFingerprint.make { game, seed in game.createLocalEncounter(now: Date(), seed: seed, johto: false) }
        #expect(off == "2ec0f4054b480742")
        #expect(LocalBattleCatalog.encounterSpecies(johto: false).allSatisfy { $0.dexNumber <= 151 })
        #expect(LocalWildEvolution.nextForms(johto: false).values.flatMap { $0 }.allSatisfy { $0.dex <= 151 })
    }

    /// `createLocalEncounter` force-unwraps the catalog entry of every species a wild draw can evolve into.
    @Test(arguments: [false, true]) func everyWildDrawAndEvolutionHasABattleCatalogEntry(johto: Bool) {
        let catalog = Set(LocalBattleCatalog.stats.species.map(\.dexNumber))
        let drawn = LocalBattleCatalog.encounterSpecies(johto: johto).map(\.dexNumber)
        let evolved = LocalWildEvolution.nextForms(johto: johto).values.flatMap { $0 }.map(\.dex)
        #expect(Set(drawn + evolved).subtracting(catalog).isEmpty)
    }

    /// Spec section 1 table, the user's answer on Hitmontop, and the babies from the third badge.
    @Test func specSpeciesOpenInTheirTier() {
        let table: [(category: String, badges: Int, dex: [Int])] = [
            ("C", 0, [161, 163, 165, 167, 187, 194, 191, 179, 183]), ("C", 3, [177, 218, 220, 204]),
            ("U", 0, [209, 206, 193, 190]),
            ("U", 3, [170, 223, 231, 216, 234, 185, 228, 198, 200, 201, 202, 203, 207, 211, 222, 213]), ("U", 5, [215]),
            ("R", 3, [152, 155, 158] + Array(LocalWildEncounterPolicy.babies)),
            ("R", 5, [214, 225, 226, 227, 235, 241, 246, 237, 106, 107]),
            ("E", 5, [169, 242]), ("E", 8, [154, 157, 160, 248]),
        ]
        for (badges, johtoBadges) in JohtoEncounterRates.states {
            let open = Dictionary(uniqueKeysWithValues: JohtoEncounterRates.unlocked(badges: badges, johtoBadges: johtoBadges, johto: true)
                .map { ($0.dexNumber, $0.category) })
            let kanto = Set(JohtoEncounterRates.unlocked(badges: badges, johto: false).map(\.dexNumber))
            for row in table {
                for dex in row.dex {
                    // Spec 2026-12-20: Johto rare and extra-rare rows count Johto badges after the eighth Kanto badge.
                    let johtoGated = dex > 151 && (row.category == "R" || row.category == "E")
                    let reached = johtoGated ? badges == 8 && johtoBadges >= row.badges : badges >= row.badges
                    #expect(open[dex] == (reached ? row.category : nil), "badges \(badges)+\(johtoBadges) #\(dex)")
                    if dex > 151 { #expect(!kanto.contains(dex)) }
                }
            }
            // Every stone, trade and friendship form and the starters' final forms are extra-rare once open.
            for dex in [169, 176, 182, 186, 192, 196, 197, 199, 208, 212, 230, 233, 242, 154, 157, 160, 248] where open[dex] != nil {
                #expect(open[dex] == "E")
            }
            // Unown opened in stage 6 (decision 15); the roamers and the three legends never join the tier draw.
            #expect([243, 244, 245, 249, 250, 251].allSatisfy { open[$0] == nil })
        }
    }

    /// Spec 2026-12-20: the babies are Johto rares, so they come with the third Johto badge after all eight Kanto badges.
    @Test func babiesComeFromTheThirdJohtoBadgeAtTheBottomOfTheWindow() throws {
        var game = try JohtoEncounterFingerprint.readyGame(levels: [40, 40, 40])
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(2).map { .init(badge: $0, earnedAt: .distantPast) }
        #expect(JohtoEncounterRates.unlocked(badges: 8, johtoBadges: 2, johto: true).allSatisfy { !LocalWildEncounterPolicy.babies.contains($0.dexNumber) })
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(3).map { .init(badge: $0, earnedAt: .distantPast) }
        // Window Lv.37-40: the babies' modelled share of 3,000 draws.
        let expected = game.localDrawShares(johto: true).filter { LocalWildEncounterPolicy.babies.contains($0.key) }.values.reduce(0, +) * 3_000
        var babies: [Int: Int] = [:]
        for johto in [true, false] {
            for seed in UInt64(0)..<3_000 {
                var copy = game
                copy.localWildEncountersSinceTrainer = 0
                let created = copy.createLocalEncounter(now: Date(), seed: seed, johto: johto)
                #expect(created)
                let wild = try #require(copy.pendingEncounter?.pokemon)
                let dex = try #require(wild.serverStats?.dexNumber)
                guard LocalWildEncounterPolicy.babies.contains(dex) else { continue }
                #expect(johto, "#\(dex) with Johto off")
                babies[dex, default: 0] += 1
                #expect(wild.progression.profile.level == game.localWildLevelRange.lowerBound)
            }
        }
        // Within four standard deviations, and every baby seen.
        #expect(abs(Double(babies.values.reduce(0, +)) - expected) <= 4 * expected.squareRoot(), "\(babies) vs \(expected)")
        #expect(babies.count == LocalWildEncounterPolicy.babies.count)
    }

    /// The cap holds for every window the party can produce (upper bound Lv.2-100) and every lead (none, Static,
    /// Magnet Pull): rows above the window drop out of their tier, and the remaining extra-rares must not overtake a
    /// more common species. Johto off included (task 1c, user decision 2026-12-18: Static used to break it at badges 6-8).
    @Test(arguments: [false, true]) func extraRareCapHoldsInEveryLevelWindow(johto: Bool) {
        var worst: (margin: Double, badges: Int, level: Int, extra: Double, other: Double)?
        for maximumLevel in 2...100 {
            for (badges, johtoBadges) in JohtoEncounterRates.states {
                for favoredType in ["", "electric", "steel"] {
                    guard let (extra, other) = JohtoEncounterRates.extremes(badges: badges, johtoBadges: johtoBadges, johto: johto,
                                                                           maximumLevel: maximumLevel, favoredType: favoredType) else { continue }
                    #expect(extra <= other + 1e-12, "badges \(badges)+\(johtoBadges) Lv.\(maximumLevel) \(favoredType): \(extra) > \(other)")
                    if favoredType == "", worst.map({ other - extra < $0.margin }) ?? true {
                        worst = (other - extra, badges, maximumLevel, extra, other)
                    }
                }
            }
        }
        if let worst { print("WORST-MARGIN johto=\(johto)", worst) }
    }

    /// Evolved forms too (`docs/domain/local-single-player.md`): after the evolution roll, an extra-rare species is no more
    /// likely than every common, uncommon and rare species, unless its own extra-rare draw (after the field cut) is
    /// already above that. Every badge, window top Lv.2-100 and lead, through the draw model of `localDrawShares`.
    @Test(arguments: [false, true], JohtoEncounterRates.leads)
    func evolvedExtraRaresKeepTheCapInEveryWindow(johto: Bool, lead: String?) throws {
        var failures: [String] = []
        for top in 2...100 {
            var game = try JohtoEncounterRates.game(windowTop: top, lead: lead)
            #expect(game.localWildLevelRange.upperBound == top)
            for badges in 1...8 {
                game.applyGymBattleResult(.init(badge: GymBadge.allCases[badges - 1], outcome: .victory))
                #expect(game.localWildLevelRange.upperBound == top)
                guard badges >= 5 else { continue } // no extra-rare tier before the fifth badge
                for johtoBadges in badges == 8 ? Array(0...8) : [0] {
                    game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(johtoBadges).map { .init(badge: $0, earnedAt: .distantPast) }
                    let draws = game.localDrawShares(johto: johto)
                    let final = game.localWildShares(acceptance: game.localExtraRareAcceptance(johto: johto), johto: johto, draws: draws).all
                    let others = final.filter { ["C", "U", "R"].contains(LocalWildEvolution.category(of: $0.key) ?? "") }.values
                    guard let floor = others.min() else { continue }
                    for (dex, share) in final where LocalWildEvolution.category(of: dex) == "E" && share > max(floor, draws[dex] ?? 0) + 1e-12 {
                        failures.append("badges \(badges)+\(johtoBadges) top \(top) \(lead ?? "none") #\(dex): \(share) > \(max(floor, draws[dex] ?? 0))")
                    }
                }
                game.earnedJohtoBadges = []
            }
        }
        #expect(failures.isEmpty, "\(failures.count): \(failures.prefix(20))")
    }

    /// The sweeps recompute odds from the policy; this draws through `createLocalEncounter` for a combination that used to
    /// break the cap (Johto off, Static lead, badge 7, window top Lv.2) and checks the draws follow `localDrawShares`.
    @Test func staticLeadDrawsFollowTheCappedOddsWithJohtoOff() throws {
        var game = try JohtoEncounterRates.game(windowTop: 2, lead: "static")
        for badge in GymBadge.allCases.prefix(7) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let draws = game.localDrawShares(johto: false)
        let extra = draws.filter { LocalWildEvolution.category(of: $0.key) == "E" }
        let floor = try #require(draws.filter { ["C", "U", "R"].contains(LocalWildEvolution.category(of: $0.key) ?? "") }.values.min())
        #expect(try #require(extra.values.max()) <= floor + 1e-12)
        let samples = 10_000
        var counts: [Int: Int] = [:]
        for seed in UInt64(0)..<UInt64(samples) {
            var copy = game
            copy.localWildEncountersSinceTrainer = 0
            let created = copy.createLocalEncounter(now: Date(), seed: seed, johto: false)
            #expect(created)
            counts[try #require(copy.pendingEncounter?.pokemon.serverStats?.dexNumber), default: 0] += 1
        }
        // Each species within four standard deviations of its modelled count, and the extra-rares together too.
        for (dex, share) in draws {
            let expected = share * Double(samples)
            #expect(abs(Double(counts[dex] ?? 0) - expected) <= 4 * expected.squareRoot() + 1, "#\(dex) \(counts[dex] ?? 0) vs \(expected)")
        }
        #expect(Set(counts.keys).isSubset(of: Set(draws.keys)))
        let expectedExtra = extra.values.reduce(0, +) * Double(samples)
        let observedExtra = Double(extra.keys.reduce(0) { $0 + (counts[$1] ?? 0) })
        #expect(abs(observedExtra - expectedExtra) <= 4 * expectedExtra.squareRoot(), "\(observedExtra) vs \(expectedExtra)")
    }

    /// `docs/domain/local-single-player.md`: no extra-rare species is more likely than a species of a more common tier.
    @Test(arguments: [false, true]) func noExtraRareOutnumbersAMoreCommonSpecies(johto: Bool) {
        for (badges, johtoBadges) in JohtoEncounterRates.states {
            let rates = JohtoEncounterRates.table(badges: badges, johtoBadges: johtoBadges, johto: johto)
            let bias = LocalBattleCatalog.fieldEncounterBias(johto: johto, maximumLevel: 100, badges: badges, johtoBadges: johtoBadges)[""]
            let scale = Double(LocalBattleCatalog.acceptanceScale)
            let extra = rates.filter { $0.category == "E" }
                .map { $0.share * Double(bias?.extraRareAcceptance[$0.dex] ?? LocalBattleCatalog.acceptanceScale) / scale }.max() ?? 0
            let lowest = rates.filter { ["C", "U", "R"].contains($0.category) }.map(\.share).min() ?? 1
            #expect(extra <= lowest + 1e-12, "badges \(badges)+\(johtoBadges)")
            // The table alone holds the cap except at Kanto 8 + Johto 5, where ten Johto rares open with only two Johto
            // extra-rares: the field cut trims each Kanto extra-rare to the rarest rare (spec 2026-12-20).
            let cut = !(bias?.extraRareAcceptance.isEmpty ?? true)
            #expect(cut == (johto && badges == 8 && johtoBadges == 5), "badges \(badges)+\(johtoBadges)")
        }
        // Kanto badge 5 keeps Chansey and Kangaskhan alone; spec 2026-12-20 moves Crobat and Blissey to Johto badge 5.
        let five = JohtoEncounterRates.table(badges: 5, johto: johto).filter { $0.category == "E" }
        #expect(five.map(\.dex) == [113, 115])
        #expect(five.allSatisfy { abs($0.share - 0.0024) < 1e-12 })
    }

    /// Same rule as today (stone evolutions at Lv.40), now reaching Bellossom once it is open.
    @Test func wildOddishAtFortyCanBecomeVileplumeOrBellossom() {
        let on = LocalWildEvolution.distribution(43, level: 40, badges: 8, johtoBadges: 6, johto: true)
        #expect((on[.species(45)] ?? 0) > 0 && (on[.species(182)] ?? 0) > 0)
        #expect(abs((on[.species(45)] ?? 0) - (on[.species(182)] ?? 0)) < 1e-12)
        let off = LocalWildEvolution.distribution(43, level: 40, badges: 6, johto: false)
        #expect((off[.species(45)] ?? 0) > 0 && off[.species(182)] == nil)
        #expect(LocalWildEvolution.distribution(43, level: 39, badges: 8, johtoBadges: 6, johto: true)[.species(182)] == nil)
    }

    /// Spec 2026-12-20-johto-rare-by-johto-badges: Johto rare and extra-rare rows wait for all eight Kanto badges and then
    /// open at their `minimumBadges` in Johto badges; Johto common and uncommon rows still follow Kanto badges.
    @Test func johtoRaresOpenWithJohtoBadgesAfterTheEighthKantoBadge() throws {
        var game = try JohtoEncounterRates.game(windowTop: 60, lead: nil)
        func johtoOpen(_ category: String) -> Set<Int> {
            Set(game.localDrawShares(johto: true).keys.filter { $0 > 151 && LocalWildEvolution.category(of: $0) == category })
        }
        for badge in GymBadge.allCases.prefix(7) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        #expect(johtoOpen("R").isEmpty && johtoOpen("E").isEmpty)
        #expect(johtoOpen("C").contains(177) && johtoOpen("U").contains(215))
        game.applyGymBattleResult(.init(badge: .earth, outcome: .victory))
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(2).map { .init(badge: $0, earnedAt: .distantPast) }
        #expect(johtoOpen("R").isEmpty && johtoOpen("E").isEmpty)
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(3).map { .init(badge: $0, earnedAt: .distantPast) }
        #expect(johtoOpen("R").isSuperset(of: [152, 155, 158]) && !johtoOpen("R").contains(246) && johtoOpen("E").isEmpty)
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(5).map { .init(badge: $0, earnedAt: .distantPast) }
        #expect(johtoOpen("R").contains(246) && johtoOpen("E") == [169, 242])
    }

    @Test func wildOddishBecomesBellossomOnlyWithTheSixthJohtoBadge() {
        #expect(LocalWildEvolution.distribution(43, level: 40, badges: 7, johtoBadges: 8, johto: true)[.species(182)] == nil)
        #expect(LocalWildEvolution.distribution(43, level: 40, badges: 8, johtoBadges: 5, johto: true)[.species(182)] == nil)
        #expect((LocalWildEvolution.distribution(43, level: 40, badges: 8, johtoBadges: 6, johto: true)[.species(182)] ?? 0) > 0)
    }

    /// Writes the per-badge rate table for docs/qa when `TEST_RUNNER_JOHTO_RATE_TABLE` names a file.
    @Test func writeRateTableWhenAsked() throws {
        guard let path = ProcessInfo.processInfo.environment["JOHTO_RATE_TABLE"] else { return }
        try JohtoEncounterRates.markdown().write(toFile: path, atomically: true, encoding: .utf8)
    }
}

enum JohtoEncounterRates {
    static let leads: [String?] = [nil, "static", "magnet-pull"]

    /// A party whose wild window tops out at `top` (see `localWildLevelRange`), led by a Pokémon with `lead`'s ability.
    static func game(windowTop top: Int, lead: String?) throws -> TrainerGame {
        let levels = top < 25 ? [top] : top == 25 ? [24, 25] : [top - 1]
        var game = try JohtoEncounterFingerprint.readyGame(levels: levels)
        if let lead {
            game.pokemon[0].ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: lead == "static" ? 9 : 42,
                                            identifier: lead, displayName: lead, supported: true)
        }
        return game
    }

    struct Row { let dex: Int; let category: String; let weight: Int; let share: Double }

    /// Kanto badges 0-8 with no Johto badge, then Johto badges 1-8 after the eighth Kanto badge.
    static let states: [(badges: Int, johtoBadges: Int)] = (0...8).map { ($0, 0) } + (1...8).map { (8, $0) }

    static func unlocked(badges: Int, johtoBadges: Int = 0, johto: Bool) -> [LocalBattleCatalog.Encounter] {
        LocalBattleCatalog.encounterSpecies(johto: johto).filter {
            LocalBattleCatalog.isOpen($0, badges: badges, johtoBadges: johtoBadges) && $0.category != "L"
        }
    }

    /// Each species' share of the tier table: tier points × weight ÷ the tier's open weight, before the level window,
    /// evolved forms and the lead's ability. An empty tier's points go to the common tier, as the draw does.
    static func table(badges: Int, johtoBadges: Int = 0, johto: Bool) -> [Row] {
        guard let basis = LocalBattleCatalog.encounters.tiers.first(where: { $0.badgeCount == badges })?.basisPoints else { return [] }
        let open = unlocked(badges: badges, johtoBadges: johtoBadges, johto: johto)
        var points = basis
        for category in ["U", "R", "E"] where !open.contains(where: { $0.category == category }) {
            points["C", default: 0] += points[category] ?? 0
        }
        return ["C", "U", "R", "E"].flatMap { category -> [Row] in
            let group = open.filter { $0.category == category }
            let total = Double(group.reduce(0) { $0 + $1.weight })
            return group.sorted { $0.dexNumber < $1.dexNumber }.map {
                Row(dex: $0.dexNumber, category: category, weight: $0.weight,
                    share: Double(points[category] ?? 0) / 10_000 * Double($0.weight) / total)
            }
        }
    }

    /// Highest extra-rare and lowest common/uncommon/rare odds for one tier and window, the way the draw sees them:
    /// rows above `maximumLevel` drop out, an empty tier's points go to common, the lead's type preference applies,
    /// and an extra-rare's share is cut by its acceptance (the rejected part is drawn from common).
    static func extremes(badges: Int, johtoBadges: Int = 0, johto: Bool, maximumLevel: Int, favoredType: String) -> (extra: Double, other: Double)? {
        guard let tier = LocalBattleCatalog.encounters.tiers.first(where: { $0.badgeCount == badges }) else { return nil }
        let types = Dictionary(uniqueKeysWithValues: LocalBattleCatalog.battle.species.map { ($0.dexNumber, $0.types) })
        let open = unlocked(badges: badges, johtoBadges: johtoBadges, johto: johto).filter { $0.minimumLevel <= maximumLevel }
        var points = tier.basisPoints
        for category in ["U", "R", "E"] where !open.contains(where: { $0.category == category }) {
            points["C", default: 0] += points[category] ?? 0
            points[category] = 0
        }
        let policy = LocalBattleCatalog.fieldEncounterBias(johto: johto, maximumLevel: maximumLevel, badges: badges, johtoBadges: johtoBadges)[favoredType]
        var extra = 0.0, other = Double.infinity
        for category in ["C", "U", "R", "E"] {
            let group = open.filter { $0.category == category }
            let total = Double(group.reduce(0) { $0 + $1.weight })
            let favored = group.filter { types[$0.dexNumber]?.contains(favoredType) == true }
            let favoredTotal = Double(favored.reduce(0) { $0 + $1.weight })
            let strength = Double(policy?.preference[category] ?? LocalBattleCatalog.acceptanceScale / 2) / Double(LocalBattleCatalog.acceptanceScale)
            for entry in group {
                let share = Double(points[category] ?? 0) / 10_000
                let ordinary = share * Double(entry.weight) / total
                let boosted = favored.contains { $0.dexNumber == entry.dexNumber } ? share * Double(entry.weight) / favoredTotal : 0
                let odds = favored.isEmpty ? ordinary : ordinary + strength * (boosted - ordinary)
                guard odds > 0 else { continue }
                if category == "E" {
                    let kept = Double(policy?.extraRareAcceptance[entry.dexNumber] ?? LocalBattleCatalog.acceptanceScale)
                    extra = max(extra, odds * kept / Double(LocalBattleCatalog.acceptanceScale))
                } else {
                    other = min(other, odds)
                }
            }
        }
        return extra > 0 ? (extra, other) : nil
    }

    static func markdown() -> String {
        let names = ["C": "일반", "U": "준희귀", "R": "희귀", "E": "초희귀"]
        func percent(_ share: Double) -> String { String(format: "%.3f%%", share * 100) }
        func name(_ dex: Int) -> String {
            PokemonDisplayName.name(for: KantoSpecies.species(dexNumber: dex)!.name, language: .korean) + (dex > 151 ? "*" : "")
        }
        var lines: [String] = []
        for badges in 0...8 {
            let rows = table(badges: badges, johto: true)
            lines += ["", "### 배지 \(badges)개", "", "| 등급 | 종 수(성도) | 가중치 | 종별 출현율 | 종 |", "| --- | --- | --- | --- | --- |"]
            for category in ["C", "U", "R", "E"] {
                let group = rows.filter { $0.category == category }
                let johto = group.filter { $0.dex > 151 }.count
                for weight in Set(group.map(\.weight)).sorted(by: >) {
                    let same = group.filter { $0.weight == weight }
                    lines.append("| \(names[category]!) | \(group.count)(\(johto)) | \(weight) | \(percent(same[0].share)) | "
                        + same.map { name($0.dex) }.joined(separator: ", ") + " |")
                }
            }
            let kanto = table(badges: badges, johto: false)
            func range(_ rows: [Row], _ category: String) -> String {
                let shares = rows.filter { $0.category == category }.map(\.share)
                guard let low = shares.min(), let high = shares.max() else { return "없음" }
                return low == high ? percent(low) : "\(percent(low))~\(percent(high))"
            }
            lines += ["", "| 등급 | 성도 켬 최소~최대 | 성도 끔 최소~최대 |", "| --- | --- | --- |"]
            for category in ["C", "U", "R", "E"] {
                lines.append("| \(names[category]!) | \(range(rows, category)) | \(range(kanto, category)) |")
            }
        }
        func margins(_ title: String, _ note: String, johto: Bool, favoredType: String) {
            lines += ["", title, "", note, "",
                      "| 배지 | 범위 윗값 | 초희귀 최대 | 더 흔한 등급 최소 | 여유 |", "| --- | --- | --- | --- | --- |"]
            for badges in 0...8 {
                let worst = (2...100).compactMap { level in
                    extremes(badges: badges, johto: johto, maximumLevel: level, favoredType: favoredType).map { (level, $0.extra, $0.other) }
                }.min { $0.2 - $0.1 < $1.2 - $1.1 }
                guard let (level, extra, other) = worst else { lines.append("| \(badges)개 | 없음 | 없음 | 없음 | 초희귀 없음 |"); continue }
                lines.append("| \(badges)개 | Lv.\(level) | \(String(format: "%.4f%%", extra * 100)) | \(String(format: "%.4f%%", other * 100)) | "
                    + "\(String(format: "%.2e", (other - extra) * 100))%p |")
            }
        }
        margins("## 레벨 범위별 최소 여유", "성도를 켜고 선두 특성이 없을 때, 레벨 범위 윗값 Lv.2~100 가운데 초희귀 한 종과 더 흔한 등급의 가장 드문 종의 차이가 가장 작은 곳이다. 초희귀 값은 받아들이는 몫을 줄인 뒤의 값이다.",
                johto: true, favoredType: "")
        margins("## 성도를 끈 정전기 선두의 최소 여유", "성도를 끄고(Release) 선두 특성이 정전기일 때 같은 방법으로 구한 값이다.",
                johto: false, favoredType: "electric")
        return lines.joined(separator: "\n") + "\n"
    }
}

enum JohtoEncounterFingerprint {
    /// Species, level, IVs, nature and shininess of wild encounters for badges 0...8 at three party levels, folded into one value.
    static func make(_ create: (inout TrainerGame, UInt64) -> Bool) throws -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ value: Int) { hash = (hash ^ UInt64(bitPattern: Int64(value))) &* 0x100_0000_01b3 }
        for levels in [[5], [30, 30, 30], [62, 60, 58]] {
            var game = try readyGame(levels: levels)
            for badges in 0...8 {
                if badges > 0 { game.applyGymBattleResult(.init(badge: GymBadge.allCases[badges - 1], outcome: .victory)) }
                for seed in UInt64(0)..<400 {
                    var copy = game
                    copy.localWildEncountersSinceTrainer = 0
                    guard create(&copy, seed), let wild = copy.pendingEncounter?.pokemon, let stats = wild.serverStats else {
                        mix(-1); continue
                    }
                    mix(stats.dexNumber); mix(wild.progression.profile.level); stats.ivs.forEach(mix)
                    stats.nature.unicodeScalars.forEach { mix(Int($0.value)) }
                    mix(wild.shiny == true ? 1 : 0); wild.moves.forEach { mix($0.moveId ?? 0) }
                }
            }
        }
        return String(hash, radix: 16)
    }

    static func readyGame(levels: [Int]) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        let party = levels.map { GamePokemon(species: "Bulbasaur", level: $0) }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        json["encounterXP"] = TrainerGame.localEncounterCredits
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
