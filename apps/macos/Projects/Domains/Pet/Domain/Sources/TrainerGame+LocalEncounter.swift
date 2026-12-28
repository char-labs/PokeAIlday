import Foundation

// Local v0.1.0 commands own one value transaction. The app persists before publishing it.
extension TrainerGame {
    public mutating func chooseLocalStarter(_ species: String, seed: UInt64 = UInt64.random(in: .min ... .max), tokenBaseline: Int? = nil,
                                            now: Date = Date(), johto: Bool = JohtoRelease.isEnabled) {
        guard pokemon.isEmpty else { return }
        chooseStarter(species, johto: johto)
        guard !pokemon.isEmpty else { return }
        var random = LocalBattleRandom(state: seed)
        pokemon[0].refreshLocalStats(random: &random)
        caughtSpecies = [pokemon[0].serverStats!.dexNumber]
        adventureStartedAt = now
        if starterPokemonID == nil { starterPokemonID = pokemon[0].id }
        if let tokenBaseline { establishTokenBaseline(tokenBaseline, resetsGrowth: false) }
    }

    public mutating func applyDesktopActivity(seconds: Int, now: Date = Date()) {
        guard seconds > 0, seconds <= 30, battle == nil, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return }
        let day = String(Int(now.timeIntervalSince1970 / 86_400))
        if localDesktopDay != day { localDesktopDay = day; localDesktopXP = 0; localDesktopSeconds = 0 }
        localDesktopSeconds += seconds
        let xp = min(60 - localDesktopXP, localDesktopSeconds / 60)
        localDesktopSeconds %= 60
        if xp > 0 {
            localDesktopXP += xp
            pokemon[index].progression.applyLocalExperience(xp)
            var random = LocalBattleRandom(state: 0)
            pokemon[index].refreshLocalStats(random: &random)
        }
        applyDesktopEncounterActivity(seconds: seconds, now: now)
    }

    public mutating func applyDesktopEncounterActivity(seconds: Int, now: Date = Date()) {
        guard isLocalCatalog, !serverAuthority, battle == nil, (1...30).contains(seconds) else { return }
        if pendingEncounter == nil && pendingCapturedPokemon == nil {
            advanceLocalEncounterGauge(by: desktopEncounterUnits(seconds: seconds), fromDesktop: true)
            _ = createLocalEncounter(now: now)
        } else { resetLocalEncounterGauge() }
    }

    private func desktopEncounterUnits(seconds: Int) -> Int {
        let ability = active?.ability?.identifier
        return seconds * Self.localEncounterCredits * EncounterGauge.unitsPerCredit * (ability == "illuminate" ? 2 : 1)
            / (Self.desktopEncounterDuration * (ability == "stench" ? 2 : 1))
    }

    /// Includes observed desktop seconds that are waiting for the next save batch, and is held back by the
    /// cooldown after the last encounter so 100% means the next save creates the encounter.
    public func encounterProgress(observedDesktopSeconds: Int, now: Date = Date()) -> Double {
        if pendingEncounter != nil { return 1 }
        guard isLocalCatalog, !serverAuthority, battle == nil, pendingCapturedPokemon == nil else { return encounterProgress }
        let observedUnits = (1...30).contains(observedDesktopSeconds) ? desktopEncounterUnits(seconds: observedDesktopSeconds) : 0
        let gauge = min(1, Double(localEncounterGaugeUnits + observedUnits) / Double(Self.localEncounterCredits * EncounterGauge.unitsPerCredit))
        let cooldown = lastResolvedAt.map { min(1, max(0, now.timeIntervalSince($0)) / Self.localEncounterCooldown) } ?? 1
        return min(gauge, cooldown)
    }

    var localEncounterGaugeUnits: Int {
        encounterXP * EncounterGauge.unitsPerCredit + encounterProgressRemainder
    }

    mutating func advanceLocalEncounterGauge(by gainedUnits: Int, fromDesktop: Bool) {
        let before = localEncounterGaugeUnits
        let wasFull = encounterXP >= Self.localEncounterCredits
        defer {
            // User decision 2026-12-17: a full gauge stands in for FRIENDSHIP_EVENT_WALKING, +1 without the 50% roll.
            if !wasFull, encounterXP >= Self.localEncounterCredits {
                for index in pokemon.indices { pokemon[index].progression.changeFriendship(low: 1, middle: 1, high: 1) }
            }
        }
        let desktopUnits = before == 0 ? 0 : encounterDesktopUnits
        (encounterXP, encounterProgressRemainder) = EncounterGauge.advance(credits: encounterXP,
            remainder: encounterProgressRemainder, gainedUnits: gainedUnits, thresholdCredits: Self.localEncounterCredits)
        if let desktopUnits {
            encounterDesktopUnits = desktopUnits + (fromDesktop ? localEncounterGaugeUnits - before : 0)
        }
    }

    mutating func resetLocalEncounterGauge() {
        encounterXP = 0
        encounterProgressRemainder = 0
        encounterDesktopUnits = nil
    }

    private func desktopContributionBucket() -> WildEncounter.DesktopContribution {
        let total = localEncounterGaugeUnits
        guard let desktop = encounterDesktopUnits, desktop >= 0, desktop <= total else { return .unknown }
        if desktop == 0 { return .tokenOnly }
        if desktop == total { return .desktopOnly }
        if desktop * 4 < total { return .mostlyToken }
        if desktop * 4 > total * 3 { return .mostlyDesktop }
        return .mixed
    }

    /// Each unique species owns fixed slots at the top of the 10,000-point roll.
    /// A locked, owned or previously caught species leaves its slots to the common pool.
    func localUniqueEncounter(for roll: Int,
                              in entries: [LocalBattleCatalog.Encounter] = LocalBattleCatalog.uniqueEncounters) -> LocalBattleCatalog.Encounter? {
        var lowerBound = 10_000
        for entry in entries {
            lowerBound -= entry.weight
            guard roll >= lowerBound else { continue }
            guard gymBadgeTier >= entry.minimumBadges, johtoBadgeTier >= entry.minimumJohtoBadges ?? 0,
                  entry.minimumLevel <= localWildLevelRange.upperBound, localLevelCenter >= entry.minimumMedianLevel ?? 0,
                  entry.requiresSpecialVictories != true || (hasDefeated(.green) && hasDefeated(.red)),
                  let species = KantoSpecies.species(dexNumber: entry.dexNumber),
                  !wildCaughtUniqueSpecies.contains(entry.dexNumber),
                  // `johto: true`: a Kanto name gives the same answer either way, and Johto entries are only drawn with it on.
                  !holdsUniqueSpecies(named: species.name, johto: true) else { return nil }
            return entry
        }
        return nil
    }

    /// Lugia, Ho-Oh and Celebi (specs 2026-12-17-johto-generation section 8, 2026-12-28-legendary-encounter-conditions):
    /// the same slots and one-per-species rules as the Kanto five,
    /// in a roll on its own stream so the tier points and the wild stream stay as they are (app choice).
    func localJohtoUniqueEncounter(seed: UInt64) -> LocalBattleCatalog.Encounter? {
        var random = LocalBattleRandom(state: seed ^ 0x4A4F_4854_4F4C_4547)
        return localUniqueEncounter(for: random.next(10_000), in: LocalBattleCatalog.johtoUniqueEncounters)
    }

    mutating func recordUniqueWildCapture(_ caught: GamePokemon, johto: Bool = JohtoRelease.isEnabled) {
        guard !serverAuthority, LocalBattleCatalog.uniqueSpeciesNames(johto: johto).contains(caught.name),
              let species = KantoSpecies.species(named: caught.name) else { return }
        wildCaughtUniqueSpecies.insert(species.dexNumber)
    }

    func uniqueWildCaptureBlock(for name: String, johto: Bool = JohtoRelease.isEnabled) -> String? {
        guard LocalBattleCatalog.uniqueSpeciesNames(johto: johto).contains(name) else { return nil }
        if holdsUniqueSpecies(named: name, johto: johto) { return TradeRejection.alreadyOwned.message }
        if let species = KantoSpecies.species(named: name), wildCaughtUniqueSpecies.contains(species.dexNumber) {
            return L10n.t("이미 직접 잡은 포켓몬이에요.")
        }
        return nil
    }

    /// Keep a slot for an outbound Pokémon until the nearby trade can no longer roll back.
    func holdsUniqueSpecies(named name: String, excluding outgoingID: UUID? = nil, johto: Bool = JohtoRelease.isEnabled) -> Bool {
        guard LocalBattleCatalog.uniqueSpeciesNames(johto: johto).contains(name) else { return false }
        return pokemon.contains { $0.name == name && $0.id != outgoingID }
            || storage.boxes.contains { box in box.slots.contains { $0?.name == name } }
            || unsettledTrade?.given.name == name
    }

    private func localEncounterSpecies(random: inout LocalBattleRandom, seed: UInt64, johto: Bool, night: Bool?) -> LocalBattleCatalog.Encounter? {
        let policy = LocalBattleCatalog.encounters
        let species = localOpenEncounters(johto: johto, night: night)
        let tier = gymBadgeTier
        guard let groups = policy.tiers.first(where: { $0.badgeCount == tier })?.basisPoints else { return nil }
        var roll = random.next(10_000)
        if roll >= 10_000 - groups["L", default: 0], let unique = localUniqueEncounter(for: roll) { return unique }
        // Checked only when no Kanto legend came, so their chances stay exact and one encounter meets one legend.
        if johto, let unique = localJohtoUniqueEncounter(seed: seed) { return unique }
        var category = "C"
        for key in ["C", "U", "R", "E"] {
            roll -= groups[key, default: 0]
            if roll < 0 { category = key; break }
        }
        let favoredType = localFavoredType
        let maximumLevel = localWildLevelRange.upperBound
        let bias = localFieldEncounterBias(johto: johto, maximumLevel: maximumLevel, night: night)[favoredType ?? ""] ?? .init()
        func select(from category: String, random: inout LocalBattleRandom) -> LocalBattleCatalog.Encounter? {
            // A species whose floor is above the window would appear over-levelled; it waits until the party catches up.
            var candidates = species.filter { $0.category == category && $0.minimumLevel <= maximumLevel }
            if candidates.isEmpty, category != "C" { return select(from: "C", random: &random) }
            if let favoredType, bias.prefersType(in: category, random: &random) {
                let favored = candidates.filter { candidate in
                    LocalBattleCatalog.battle.species.first { $0.dexNumber == candidate.dexNumber }?.types.contains(favoredType) == true
                }
                if !favored.isEmpty { candidates = favored }
            }
            var choice = random.next(candidates.reduce(0) { $0 + $1.weight })
            return candidates.first { candidate in choice -= candidate.weight; return choice < 0 }
        }
        let selected = select(from: category, random: &random)
        if category == "E", let selected,
           let keep = bias.extraRareAcceptance[selected.dexNumber],
           random.next(LocalBattleCatalog.acceptanceScale) >= keep {
            return select(from: "C", random: &random)
        }
        return selected
    }

    /// The rows a tier draw can pick now (`LocalBattleCatalog.isOpen`).
    func localOpenEncounters(johto: Bool, night: Bool?) -> [LocalBattleCatalog.Encounter] {
        LocalBattleCatalog.encounterSpecies(johto: johto, night: night).filter {
            LocalBattleCatalog.isOpen($0, badges: gymBadgeTier, johtoBadges: johtoBadgeTier)
        }
    }

    func localFieldEncounterBias(johto: Bool, maximumLevel: Int, night: Bool?) -> [String: LocalBattleCatalog.FieldEncounterBias] {
        LocalBattleCatalog.fieldEncounterBias(johto: johto, maximumLevel: maximumLevel, night: night, badges: gymBadgeTier, johtoBadges: johtoBadgeTier)
    }

    /// The type the lead's field ability prefers in wild draws (Static: electric, Magnet Pull: steel).
    var localFavoredType: String? {
        switch pokemon.first?.ability?.identifier {
        case "static": "electric"
        case "magnet-pull": "steel"
        default: nil
        }
    }

    /// Each open row's chance to be drawn, the way `localEncounterSpecies` draws it: the tier roll (an empty tier goes to
    /// common), the lead's type preference, and an extra-rare's acceptance with the rest drawn from common.
    /// Legendary slots are left out, as in `localWildShares`.
    func localDrawShares(johto: Bool = JohtoRelease.isEnabled, night: Bool? = nil) -> [Int: Double] {
        let tier = gymBadgeTier, top = localWildLevelRange.upperBound, scale = Double(LocalBattleCatalog.acceptanceScale)
        guard let basis = LocalBattleCatalog.encounters.tiers.first(where: { $0.badgeCount == tier })?.basisPoints else { return [:] }
        let open = localOpenEncounters(johto: johto, night: night).filter { $0.minimumLevel <= top && $0.category != "L" }
        let favoredType = localFavoredType
        let bias = localFieldEncounterBias(johto: johto, maximumLevel: top, night: night)[favoredType ?? ""] ?? .init()
        func pick(_ category: String) -> [(dex: Int, share: Double)] {
            let group = open.filter { $0.category == category }
            let total = Double(group.reduce(0) { $0 + $1.weight })
            let favored = group.filter { entry in
                favoredType.map { LocalBattleCatalog.battle.species.first { $0.dexNumber == entry.dexNumber }?.types.contains($0) == true } ?? false
            }
            let favoredTotal = Double(favored.reduce(0) { $0 + $1.weight })
            let strength = favored.isEmpty ? 0 : Double(bias.preference[category] ?? LocalBattleCatalog.acceptanceScale / 2) / scale
            return group.map { entry in
                let preferred = favored.contains { $0.dexNumber == entry.dexNumber } ? Double(entry.weight) / favoredTotal : 0
                return (entry.dexNumber, (1 - strength) * Double(entry.weight) / total + strength * preferred)
            }
        }
        var shares: [Int: Double] = [:]
        func draw(_ category: String, _ mass: Double) {
            let drawn = open.contains { $0.category == category } ? category : "C"
            for (dex, share) in pick(drawn) {
                let kept = drawn == "E" ? Double(bias.extraRareAcceptance[dex] ?? LocalBattleCatalog.acceptanceScale) / scale : 1
                shares[dex, default: 0] += mass * share * kept
                if kept < 1 { draw("C", mass * share * (1 - kept)) }
            }
        }
        for category in ["C", "U", "R", "E"] { draw(category, Double(basis[category] ?? 0) / 10_000) }
        return shares
    }

    /// Spec 2026-12-11-wild-evolved-encounters: a common or uncommon draw may become its evolved form. Its own stream,
    /// so encounters below every evolution level keep the species and stats a seed gave before.
    func localWildEvolution(of selected: LocalBattleCatalog.Encounter, level: inout Int, seed: UInt64,
                            johto: Bool = JohtoRelease.isEnabled, night: Bool? = nil) -> Int {
        guard selected.category == "C" || selected.category == "U" else { return selected.dexNumber }
        var random = LocalBattleRandom(state: seed ^ 0x4556_4F4C_5645_5749)
        let tier = gymBadgeTier
        let acceptance = localExtraRareAcceptance(johto: johto, night: night)
        switch LocalWildEvolution.evolve(selected.dexNumber, level: level, badges: tier, johtoBadges: johtoBadgeTier, acceptance: acceptance,
                                         johto: johto, random: &random) {
        case .species(let dex): return dex
        case .drawAgain:
            let maximumLevel = localWildLevelRange.upperBound
            let others = localOpenEncounters(johto: johto, night: night).filter {
                $0.category == selected.category && $0.minimumLevel <= maximumLevel && $0.dexNumber != selected.dexNumber
            }
            var choice = random.next(max(1, others.reduce(0) { $0 + $1.weight }))
            guard let other = others.first(where: { choice -= $0.weight; return choice < 0 }) else { return selected.dexNumber }
            level = max(other.minimumLevel, level)
            if case .species(let dex) = LocalWildEvolution.evolve(other.dexNumber, level: level, badges: tier, johtoBadges: johtoBadgeTier,
                                                                  acceptance: acceptance, johto: johto, random: &random) { return dex }
            return other.dexNumber
        }
    }

    /// New wild levels: the party median −2…+1, one lower until any owned Pokémon reaches Lv.25, within Lv.2–100.
    var localWildLevelRange: ClosedRange<Int> {
        guard !pokemon.isEmpty else { return 2...2 }
        let center = localLevelCenter
        return max(2, center - 2)...min(100, max(2, center + 1))
    }

    /// The party's median level, one lower until any owned Pokémon reaches Lv.25; wild and trainer levels start here.
    var localLevelCenter: Int {
        let levels = pokemon.map { $0.progression.profile.level }.sorted()
        guard !levels.isEmpty else { return 2 }
        let median = levels.count.isMultiple(of: 2) ? (levels[levels.count / 2 - 1] + levels[levels.count / 2]) / 2 : levels[levels.count / 2]
        return highestOwnedLevel >= 25 ? median : median - 1
    }

    /// Each stat's IV within ±5 of the party's median IV for that stat, or 0…31 with no known IVs.
    func localWildIVs(random: inout LocalBattleRandom) -> [Int] {
        (0..<6).map { stat -> Int in
            let known = pokemon.compactMap { $0.serverStats?.ivs[stat] }.sorted()
            guard !known.isEmpty else { return random.next(32) }
            let center = known.count.isMultiple(of: 2) ? (known[known.count / 2 - 1] + known[known.count / 2]) / 2 : known[known.count / 2]
            let lower = max(0, center - 5), upper = min(31, center + 5)
            return lower + random.next(upper - lower + 1)
        }
    }

    static let recentWildSpeciesLimit = 5
    static let localWildRedraws = 20

    @discardableResult
    mutating func createLocalEncounter(now: Date, seed: UInt64 = UInt64.random(in: .min ... .max),
                                       johto: Bool = JohtoRelease.isEnabled) -> Bool {
        guard encounterXP >= Self.localEncounterCredits, pendingEncounter == nil, battle == nil, pendingCapturedPokemon == nil,
              lastResolvedAt.map({ now.timeIntervalSince($0) >= Self.localEncounterCooldown }) ?? true, active != nil else { return false }
        if localWildEncountersSinceTrainer >= LocalTrainerClass.wildEncountersBeforeTrainer, createLocalTrainerEncounter(now: now, seed: seed, johto: johto) {
            return true
        }
        func announce(_ wild: GamePokemon) {
            pendingEncounter = WildEncounter(pokemon: wild, createdAt: now, analyticsID: UUID(),
                                             analyticsDesktopContribution: desktopContributionBucket())
            resetLocalEncounterGauge()
            localWildEncountersSinceTrainer += 1
            message = PokemonDisplayName.wildAnnouncement(for: wild)
        }
        // Spec 2026-12-17-johto-generation section 8: roamers are drawn before the tier roll, on their own stream.
        if johto, let roamer = drawRoamingLegend(seed: seed) { announce(roamer); return true }
        // Spec 2026-12-15-wild-first-stage-variety item 2: a first stage seen in the last five wilds is drawn again.
        // The first attempt uses the seed as before, so encounters that do not rest stay the same.
        var random = LocalBattleRandom(state: seed)
        var level = 0, dex = 0
        let night: Bool? = johto ? PetProgression.isNight(now) : nil
        for attempt in 0...Self.localWildRedraws {
            let attemptSeed = seed &+ UInt64(attempt) &* 0x9E37_79B9_7F4A_7C15
            random = LocalBattleRandom(state: attemptSeed)
            guard let selected = localEncounterSpecies(random: &random, seed: attemptSeed, johto: johto, night: night) else { return false }
            let window = localWildLevelRange
            level = max(selected.minimumLevel, window.lowerBound + random.next(window.count))
            // App choice (spec 2026-12-17-johto-generation section 1): a baby comes at the bottom of the window.
            if LocalWildEncounterPolicy.babies.contains(selected.dexNumber) { level = max(selected.minimumLevel, window.lowerBound) }
            if selected.fixedLevel == true { level = selected.minimumLevel }
            dex = localWildEvolution(of: selected, level: &level, seed: attemptSeed, johto: johto, night: night)
            if !recentWildSpecies.contains(dex) || !LocalWildEvolution.restsAfterAppearing(dex, johto: johto) { break }
        }
        recentWildSpecies = Array((recentWildSpecies + [dex]).suffix(Self.recentWildSpeciesLimit))
        let species = LocalBattleCatalog.stats.species.first { $0.dexNumber == dex }!
        var wild = GamePokemon(species: species.name, level: level)
        let ivs = localWildIVs(random: &random)
        let synchronizedNature = active?.ability?.identifier == "synchronize" && random.next(2) == 0 ? active?.serverStats?.nature : nil
        wild.refreshLocalStats(random: &random, initialIVs: ivs, initialNature: synchronizedNature)
        if !serverAuthority, activitySyncVersion == 0, LocalWildEncounterPolicy.rollShiny(seed: seed) { wild.shiny = true }
        if dex == UnownForm.dexNumber { wild.unownForm = localUnownForm(seed: seed) }
        if !serverAuthority, activitySyncVersion == 0 { LocalWildEncounterPolicy.teachVoltTackle(to: &wild, seed: seed) }
        announce(wild)
        return true
    }

    /// Spec 2026-12-04-local-trainer-battles item 1: the whole party is drawn now so the saved encounter stays the same.
    private mutating func createLocalTrainerEncounter(now: Date, seed: UInt64, johto: Bool) -> Bool {
        // Kept off the wild stream so wild encounters for a seed do not change.
        var random = LocalBattleRandom(state: seed ^ 0x5452_4149_4E45_5231)
        // Classes whose original Pokémon are all above the party's level (Bikers at Lv.5) wait until it catches up.
        let classes = LocalTrainerClass.available(johto: johto)
        let start = random.next(classes.count)
        var drawn: (trainer: LocalTrainerClass, party: [GamePokemon])?
        for offset in classes.indices where drawn == nil {
            let trainer = classes[(start + offset) % classes.count]
            let party = localTrainerParty(trainer, johto: johto, random: &random)
            if !party.isEmpty { drawn = (trainer, party) }
        }
        guard let (trainer, party) = drawn, let first = party.first else { return false }
        pendingEncounter = WildEncounter(pokemon: first, createdAt: now,
                                         trainer: .init(classID: trainer.id, remainingOpponents: Array(party.dropFirst())))
        resetLocalEncounterGauge()
        localWildEncountersSinceTrainer = 0
        message = L10n.t("{name|이/가} 승부를 걸어왔다!", ["name": trainer.name])
        return true
    }

    /// The next gauge encounter is a trainer (the waiting field says so before it comes).
    public var isLocalTrainerNext: Bool {
        isLocalCatalog && localWildEncountersSinceTrainer >= LocalTrainerClass.wildEncountersBeforeTrainer
    }
}

extension LocalBattleCatalog {
    static let acceptanceScale = 1_000_000

    struct FieldEncounterBias {
        var preference: [String: Int] = [:]
        var extraRareAcceptance: [Int: Int] = [:]

        func prefersType(in category: String, random: inout LocalBattleRandom) -> Bool {
            guard let strength = preference[category] else { return random.next(2) == 0 }
            return random.next(acceptanceScale) < strength
        }
    }

    /// Species odds in group basis points: ordinary + strength × delta.
    private struct SpeciesOdds {
        let dex: Int
        let ordinary: Double
        let delta: Double

        func at(_ strength: Double) -> Double { ordinary + strength * delta }
    }

    /// Rows above the window's top level drop out of their tier, so the cap is worked out per window top (Lv.2-100):
    /// a smaller extra-rare pool would otherwise raise one species above a more common one (task 1c, user decision
    /// 2026-12-18: with Johto off this changes only Static leads at badges 5-8 in windows below Lv.55).
    /// Worked out from the open rows on each call, since Johto badges also change them (spec 2026-12-20).
    static func fieldEncounterBias(johto: Bool, maximumLevel: Int, night: Bool? = nil, badges: Int, johtoBadges: Int) -> [String: FieldEncounterBias] {
        let level = min(100, max(2, maximumLevel))
        let open = encounterSpecies(johto: johto, night: night).filter { $0.minimumLevel <= level && isOpen($0, badges: badges, johtoBadges: johtoBadges) }
        guard let tier = encounters.tiers.first(where: { $0.badgeCount == badges }) else { return [:] }
        return makeFieldEncounterBias(open: open, tier: tier)
    }

    private static func makeFieldEncounterBias(open species: [Encounter], tier: Tier) -> [String: FieldEncounterBias] {
        let types = Dictionary(uniqueKeysWithValues: battle.species.map { ($0.dexNumber, $0.types) })
        var result: [String: FieldEncounterBias] = [:]
        if tier.basisPoints["E", default: 0] > 0 {
            let groups = Dictionary(grouping: species, by: \.category)
            // A tier with nothing open is drawn from common, as `localEncounterSpecies` does.
            var basisPoints = tier.basisPoints
            for category in ["U", "R", "E"] where groups[category, default: []].isEmpty {
                basisPoints["C", default: 0] += basisPoints[category] ?? 0
                basisPoints[category] = 0
            }
            for favoredType in ["", "electric", "steel"] {
                func odds(for category: String) -> [SpeciesOdds] {
                    let group = groups[category, default: []]
                    let total = group.reduce(0) { $0 + $1.weight }
                    let favored = group.filter { types[$0.dexNumber]?.contains(favoredType) == true }
                    let favoredTotal = favored.reduce(0) { $0 + $1.weight }
                    return group.map { entry in
                        let points = Double(basisPoints[category, default: 0] * entry.weight)
                        let ordinary = points / Double(total)
                        let matches = types[entry.dexNumber]?.contains(favoredType) == true
                        let preferred = matches ? points / Double(favoredTotal) : 0
                        return SpeciesOdds(dex: entry.dexNumber, ordinary: ordinary, delta: favoredTotal == 0 ? 0 : preferred - ordinary)
                    }
                }
                let lowerGroups = ["C", "U", "R"].map { (category: $0, species: odds(for: $0)) }
                let lower = lowerGroups.flatMap(\.species)
                let extra = odds(for: "E")
                var bias = FieldEncounterBias()
                if favoredType == "electric", extra.contains(where: { $0.delta > 0 }) {
                    // Find where a rising extra-rare probability would first cross a lower rarity.
                    var strength = 0.5
                    for rare in extra {
                        for other in lower where rare.delta > other.delta {
                            strength = min(strength, (other.ordinary - rare.ordinary) / (rare.delta - other.delta))
                        }
                    }
                    if strength < 0.5 {
                        let tickets = Int(max(0, strength) * Double(acceptanceScale))
                        let safeStrength = Double(tickets) / Double(acceptanceScale)
                        let highestExtra = extra.map { $0.at(safeStrength) }.max() ?? 0
                        bias.preference["E"] = tickets
                        for group in lowerGroups where group.species.contains(where: { $0.at(0.5) < highestExtra }) {
                            bias.preference[group.category] = tickets
                        }
                    }
                }

                // Only surplus above the actual lower-rarity floor needs a common reroll.
                func strength(for category: String) -> Double {
                    Double(bias.preference[category] ?? acceptanceScale / 2) / Double(acceptanceScale)
                }
                let ceiling = lowerGroups.flatMap { group in group.species.map { $0.at(strength(for: group.category)) } }
                    .filter { $0 > 0 }.min() ?? .infinity
                for entry in extra {
                    let points = entry.at(strength(for: "E"))
                    if points > ceiling { bias.extraRareAcceptance[entry.dex] = Int(Double(acceptanceScale) * ceiling / points) }
                }
                result[favoredType] = bias
            }
        }
        return result
    }
}
