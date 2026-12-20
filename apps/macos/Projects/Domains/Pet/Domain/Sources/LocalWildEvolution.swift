import Foundation

/// Spec 2026-12-11-wild-evolved-encounters (not in HGSS, which uses route tables): a common or uncommon wild
/// whose level has reached its next form's level becomes that form 80% of the time plus 2 points per badge
/// (spec 2026-12-15-wild-first-stage-variety), one step after another.
/// An extra-rare form reached this way is held to the rarest common species' share.
enum LocalWildEvolution {
    static func evolveShare(badges: Int) -> Double { 0.8 + 0.02 * Double(min(8, max(0, badges))) }
    /// Stone and trade evolutions have no level of their own.
    static let stoneOrTradeLevel = 40
    /// Kept extra-rare: Arcanine and Gyarados. Growlithe and Magikarp past their level are drawn again instead.
    static let keptRare: Set<Int> = [59, 130]
    static let rollScale = 1_000_000

    struct Step: Equatable { let dex: Int; let level: Int }

    /// Every next form in the app's catalog with the wild level it needs. Without Johto (stage 4) no wild draw evolves
    /// into a #152+ species; with it, friendship and held-item trade evolutions join the stone and trade ones at Lv.40.
    static func nextForms(johto: Bool = JohtoRelease.isEnabled) -> [Int: [Step]] { johto ? johtoNextForms : kantoNextForms }
    private static let kantoNextForms = makeNextForms(johto: false)
    private static let johtoNextForms = makeNextForms(johto: true)

    private static func makeNextForms(johto: Bool) -> [Int: [Step]] {
        let table = Dictionary(uniqueKeysWithValues: LocalBattleCatalog.encounterSpecies(johto: johto).map { ($0.dexNumber, $0.minimumLevel) })
        var edges: [Int: [(dex: Int, level: Int)]] = [:]
        for species in KantoSpecies.catalog {
            if let next = species.evolution { edges[species.dexNumber, default: []].append((next.targetDexNumber, next.minimumLevel)) }
        }
        var others = KantoSpecies.tradeEvolutions.map { $0 } + KantoSpecies.stoneEvolutions.values.flatMap { $0 }
        if johto { others += KantoSpecies.heldItemTradeEvolutions.map { ($0.key, $0.value.target) } + PetProgression.friendshipEvolutions.map { $0 } }
        for (source, target) in others { edges[source, default: []].append((target, stoneOrTradeLevel)) }
        return edges.mapValues { $0.filter { johto || $0.dex <= 151 } }.filter { !$0.value.isEmpty }.mapValues { steps in
            steps.map { Step(dex: $0.dex, level: max($0.level, table[$0.dex] ?? 0)) }.sorted { $0.dex < $1.dex }
        }
    }

    enum Outcome: Hashable {
        case species(Int)
        /// A source whose next form is kept rare: draw another species of the group.
        case drawAgain

        var order: Int { if case .species(let dex) = self { dex } else { .max } }
    }

    /// What a draw of `dex` at `level` becomes. `acceptance` is the share of each extra-rare form's evolutions kept;
    /// the rest stay at the form before it.
    static func distribution(_ dex: Int, level: Int, badges: Int, johtoBadges: Int = 0, acceptance: [Int: Double] = [:],
                             johto: Bool = JohtoRelease.isEnabled) -> [Outcome: Double] {
        let nextForms = nextForms(johto: johto)
        let rate = evolveShare(badges: badges)
        var result: [Outcome: Double] = [:]
        var pending: [(dex: Int, share: Double)] = [(dex, 1)]
        while let (current, share) = pending.popLast() {
            let reached = nextForms[current, default: []].filter { level >= $0.level }
            let open = reached.filter { !keptRare.contains($0.dex) && isUnlocked($0.dex, badges: badges, johtoBadges: johtoBadges) }
            guard !open.isEmpty else {
                if current == dex, reached.contains(where: { keptRare.contains($0.dex) }) {
                    result[.drawAgain, default: 0] += share * rate
                    result[.species(current), default: 0] += share * (1 - rate)
                } else {
                    result[.species(current), default: 0] += share
                }
                continue
            }
            result[.species(current), default: 0] += share * (1 - rate)
            for step in open {
                let each = share * rate / Double(open.count)
                let kept = acceptance[step.dex] ?? 1
                result[.species(current), default: 0] += each * (1 - kept)
                pending.append((step.dex, each * kept))
            }
        }
        return result
    }

    static func evolve(_ dex: Int, level: Int, badges: Int, johtoBadges: Int = 0, acceptance: [Int: Double] = [:],
                       johto: Bool = JohtoRelease.isEnabled, random: inout LocalBattleRandom) -> Outcome {
        let outcomes = distribution(dex, level: level, badges: badges, johtoBadges: johtoBadges, acceptance: acceptance, johto: johto).sorted { $0.key.order < $1.key.order }
        guard outcomes.count > 1 else { return outcomes.first?.key ?? .species(dex) }
        var roll = Double(random.next(rollScale)) / Double(rollScale)
        for (outcome, share) in outcomes {
            roll -= share
            if roll < 0 { return outcome }
        }
        return outcomes[outcomes.count - 1].key
    }

    /// Kanto entries are the same with or without Johto, and a #152+ dex is only asked about with it on.
    private static let entries = Dictionary(uniqueKeysWithValues: LocalBattleCatalog.johtoEncounterSpecies.map { ($0.dexNumber, $0) })

    static func isUnlocked(_ dex: Int, badges: Int, johtoBadges: Int) -> Bool {
        entries[dex].map { LocalBattleCatalog.isOpen($0, badges: badges, johtoBadges: johtoBadges) } ?? false
    }

    static func category(of dex: Int) -> String? { entries[dex]?.category }

    private static let kantoEvolvedForms = Set(kantoNextForms.values.flatMap { $0.map(\.dex) })
    private static let johtoEvolvedForms = Set(johtoNextForms.values.flatMap { $0.map(\.dex) })

    /// Spec 2026-12-15-wild-first-stage-variety item 2: a common or uncommon species that evolves and is no
    /// other species' evolution rests while it is among the last wild encounters.
    static func restsAfterAppearing(_ dex: Int, johto: Bool = JohtoRelease.isEnabled) -> Bool {
        (category(of: dex) == "C" || category(of: dex) == "U") && nextForms(johto: johto)[dex] != nil
            && !(johto ? johtoEvolvedForms : kantoEvolvedForms).contains(dex)
    }
}

extension TrainerGame {
    struct LocalWildShares {
        /// Each species' share of a wild encounter.
        var all: [Int: Double] = [:]
        /// The part of an extra-rare form's share that came from an evolved common or uncommon draw.
        var evolvedExtraRare: [Int: Double] = [:]
    }

    /// Expected shares at this badge count and level window, before the lead's type preference and legendaries.
    /// `draws`: each row's chance to be drawn (`localDrawShares`); without it, tier points × weight, ignoring the lead.
    func localWildShares(acceptance: [Int: Double], johto: Bool = JohtoRelease.isEnabled, draws: [Int: Double]? = nil,
                         night: Bool? = nil) -> LocalWildShares {
        let tier = gymBadgeTier, johtoTier = johtoBadgeTier, window = localWildLevelRange
        guard let basis = LocalBattleCatalog.encounters.tiers.first(where: { $0.badgeCount == tier })?.basisPoints else { return .init() }
        func candidates(_ category: String) -> [LocalBattleCatalog.Encounter] {
            localOpenEncounters(johto: johto, night: night).filter { $0.category == category && $0.minimumLevel <= window.upperBound }
        }
        var shares = LocalWildShares()
        func add(_ dex: Int, _ share: Double, evolved: Bool) {
            shares.all[dex, default: 0] += share
            if evolved, LocalWildEvolution.category(of: dex) == "E" { shares.evolvedExtraRare[dex, default: 0] += share }
        }
        var points = Dictionary(uniqueKeysWithValues: ["C", "U", "R", "E"].map { ($0, Double(basis[$0, default: 0]) / 10_000) })
        // A rarity with nothing unlocked is drawn from the common pool, as `localEncounterSpecies` does.
        for category in ["U", "R", "E"] where candidates(category).isEmpty { points["C", default: 0] += points[category] ?? 0 }
        for category in ["C", "U", "R", "E"] {
            let group = candidates(category)
            let total = Double(group.reduce(0) { $0 + $1.weight })
            for entry in group {
                let entryShare = (draws.map { $0[entry.dexNumber] ?? 0 } ?? (points[category] ?? 0) * Double(entry.weight) / total)
                    / Double(window.count)
                for drawn in window {
                    let level = max(entry.minimumLevel, drawn)
                    guard category == "C" || category == "U" else { add(entry.dexNumber, entryShare, evolved: false); continue }
                    for (outcome, share) in LocalWildEvolution.distribution(entry.dexNumber, level: level, badges: tier, johtoBadges: johtoTier, acceptance: acceptance, johto: johto) {
                        guard case .species(let dex) = outcome else {
                            let others = group.filter { $0.dexNumber != entry.dexNumber }
                            let othersTotal = Double(others.reduce(0) { $0 + $1.weight })
                            for other in others {
                                let otherShare = entryShare * share * Double(other.weight) / othersTotal
                                let otherLevel = max(other.minimumLevel, level)
                                for (redrawn, part) in LocalWildEvolution.distribution(other.dexNumber, level: otherLevel, badges: tier, johtoBadges: johtoTier, acceptance: acceptance, johto: johto) {
                                    guard case .species(let final) = redrawn else { add(other.dexNumber, otherShare * part, evolved: false); continue }
                                    add(final, otherShare * part, evolved: final != other.dexNumber)
                                }
                            }
                            continue
                        }
                        add(dex, entryShare * share, evolved: dex != entry.dexNumber)
                    }
                }
            }
        }
        return shares
    }

    /// The share of each extra-rare form's evolutions kept so that it is no more common than the rarest common species.
    /// When its own extra-rare draw is already above that, none are kept and it stays at that draw.
    /// That species' share does not grow when fewer evolutions are kept, so one pass with every evolution kept is enough.
    /// With Johto (task 1c) the ceiling is the rarest common, uncommon or rare species as actually drawn (`localDrawShares`:
    /// the lead's preference and the field cut), since the Johto pools can leave an uncommon or rare species below every
    /// common one. Johto off keeps the original ceiling, which the window sweep shows already holds that cap.
    func localExtraRareAcceptance(johto: Bool = JohtoRelease.isEnabled, night: Bool? = nil) -> [Int: Double] {
        let open = johto ? localWildShares(acceptance: [:], johto: true, draws: localDrawShares(johto: true, night: night), night: night)
                         : localWildShares(acceptance: [:], johto: false)
        let lower: Set<String> = johto ? ["C", "U", "R"] : ["C"]
        guard let ceiling = open.all.filter({ lower.contains(LocalWildEvolution.category(of: $0.key) ?? "") }).values.min() else { return [:] }
        return Dictionary(uniqueKeysWithValues: open.evolvedExtraRare.map { dex, evolved in
            let drawn = (open.all[dex] ?? 0) - evolved
            return (dex, min(1, max(0, (ceiling - drawn) / evolved)))
        })
    }
}
