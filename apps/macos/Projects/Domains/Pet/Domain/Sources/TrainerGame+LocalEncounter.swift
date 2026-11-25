import Foundation

// Local v0.1.0 commands own one value transaction. The app persists before publishing it.
extension TrainerGame {
    public mutating func chooseLocalStarter(_ species: String, seed: UInt64 = UInt64.random(in: .min ... .max), tokenBaseline: Int? = nil,
                                            now: Date = Date()) {
        guard pokemon.isEmpty else { return }
        chooseStarter(species)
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

    /// Includes observed desktop seconds that are waiting for the next save batch.
    public func encounterProgress(observedDesktopSeconds: Int) -> Double {
        if pendingEncounter != nil { return 1 }
        guard isLocalCatalog, !serverAuthority, battle == nil, pendingCapturedPokemon == nil,
              (1...30).contains(observedDesktopSeconds) else { return encounterProgress }
        let units = localEncounterGaugeUnits + desktopEncounterUnits(seconds: observedDesktopSeconds)
        return min(1, Double(units) / Double(Self.localEncounterCredits * EncounterGauge.unitsPerCredit))
    }

    var localEncounterGaugeUnits: Int {
        encounterXP * EncounterGauge.unitsPerCredit + encounterProgressRemainder
    }

    mutating func advanceLocalEncounterGauge(by gainedUnits: Int, fromDesktop: Bool) {
        let before = localEncounterGaugeUnits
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

    @discardableResult
    mutating func createLocalEncounter(now: Date, seed: UInt64 = UInt64.random(in: .min ... .max)) -> Bool {
        guard encounterXP >= Self.localEncounterCredits, pendingEncounter == nil, battle == nil, pendingCapturedPokemon == nil,
              lastResolvedAt.map({ now.timeIntervalSince($0) >= 180 }) ?? true, active != nil else { return false }
        var random = LocalBattleRandom(state: seed)
        let policy = LocalBattleCatalog.encounters
        let eligible = policy.species.filter { $0.minimumBadges <= gymBadgeTier }
        let uncaught = eligible.filter { $0.category == "L" && !caughtSpecies.contains($0.dexNumber) }
        let groups = policy.tiers.first { $0.badgeCount == gymBadgeTier }!.basisPoints
        var roll = random.next(10_000)
        var category = "C"
        for key in ["C", "U", "R", "E", "L"] {
            roll -= groups[key, default: 0]
            if roll < 0 { category = key; break }
        }
        if !uncaught.isEmpty && legendaryEncounterCount >= policy.legendaryGuarantee - 1 { category = "L" }
        var candidates = category == "L" && !uncaught.isEmpty ? uncaught : eligible.filter { $0.category == category }
        let favoredType = active?.ability?.identifier == "static" ? "electric" : active?.ability?.identifier == "magnet-pull" ? "steel" : nil
        if let favoredType, random.next(2) == 0 {
            let favored = candidates.filter { candidate in LocalBattleCatalog.battle.species.first(where: { $0.dexNumber == candidate.dexNumber })?.types.contains(favoredType) == true }
            if !favored.isEmpty { candidates = favored }
        }
        guard !candidates.isEmpty else { return false }
        roll = random.next(candidates.reduce(0) { $0 + $1.weight })
        let selected = candidates.first { candidate in roll -= candidate.weight; return roll < 0 }!
        let levels = pokemon.map { $0.progression.profile.level }.sorted()
        let median = levels.count.isMultiple(of: 2) ? (levels[levels.count / 2 - 1] + levels[levels.count / 2]) / 2 : levels[levels.count / 2]
        let species = LocalBattleCatalog.stats.species.first { $0.dexNumber == selected.dexNumber }!
        // Until a party or boxed Pokémon reaches Lv.25, wild Pokémon appear one level lower.
        let center = highestOwnedLevel >= 25 ? median : median - 1
        let lowerLevel = max(2, center - 2), upperLevel = min(100, max(2, center + 1))
        var wild = GamePokemon(species: species.name, level: max(selected.minimumLevel, lowerLevel + random.next(upperLevel - lowerLevel + 1)))
        let ivs = (0..<6).map { stat -> Int in
            let known = pokemon.compactMap { $0.serverStats?.ivs[stat] }.sorted()
            guard !known.isEmpty else { return random.next(32) }
            let center = known.count.isMultiple(of: 2) ? (known[known.count / 2 - 1] + known[known.count / 2]) / 2 : known[known.count / 2]
            let lower = max(0, center - 5), upper = min(31, center + 5)
            return lower + random.next(upper - lower + 1)
        }
        let synchronizedNature = active?.ability?.identifier == "synchronize" && random.next(2) == 0 ? active?.serverStats?.nature : nil
        wild.refreshLocalStats(random: &random, initialIVs: ivs, initialNature: synchronizedNature)
        if !serverAuthority, activitySyncVersion == 0, LocalWildEncounterPolicy.rollShiny(seed: seed) { wild.shiny = true }
        legendaryEncounterCount = uncaught.isEmpty || category == "L" ? 0 : legendaryEncounterCount + 1
        pendingEncounter = WildEncounter(pokemon: wild, createdAt: now, analyticsID: UUID(),
                                         analyticsDesktopContribution: desktopContributionBucket())
        resetLocalEncounterGauge()
        message = PokemonDisplayName.wildAnnouncement(for: wild)
        return true
    }
}
