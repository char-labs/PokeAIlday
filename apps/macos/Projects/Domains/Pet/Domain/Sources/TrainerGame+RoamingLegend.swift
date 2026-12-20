import Foundation

/// Roaming Raikou, Entei and Suicune (spec 2026-12-17-johto-generation section 8). HGSS roams Raikou and Entei over
/// map routes (`field_roamer.c`); the app has no map, so each is a per-encounter chance instead (app choice).
extension TrainerGame {
    static let roamingLegendDex = [243, 244, 245]
    /// HGSS `Save_CreateRoamerByID` creates Raikou and Entei at Lv.40.
    static let roamingLegendMinimumLevel = 40
    /// Chances out of 10,000 per encounter: 0.3% before the first meeting, 0.5% after (user decision 2026-12-20, spec section 8).
    static let roamingChanceUnmet = 30
    static let roamingChanceMet = 50

    /// This roamer's chance out of 10,000 for the next wild encounter, 0 while it cannot appear.
    func roamingLegendChance(of dex: Int, johto: Bool = JohtoRelease.isEnabled) -> Int {
        guard johto, gymBadgeTier >= 8, Self.roamingLegendDex.contains(dex), !wildCaughtUniqueSpecies.contains(dex),
              let name = KantoSpecies.species(dexNumber: dex)?.name, !holdsUniqueSpecies(named: name, johto: true) else { return 0 }
        if roamingLegends.contains(where: { $0.name == name }) { return Self.roamingChanceMet }
        // Like the Kanto legends, an unmet roamer waits until the party's window reaches its level.
        return localWildLevelRange.upperBound >= Self.roamingLegendMinimumLevel ? Self.roamingChanceUnmet : 0
    }

    /// The roamer this encounter meets, if any. Its own stream, so the normal draw for a seed is unchanged.
    /// A first meeting creates it and saves it as met.
    mutating func drawRoamingLegend(seed: UInt64) -> GamePokemon? {
        var random = LocalBattleRandom(state: seed ^ 0x524F_414D_4552_5331)
        var roll = random.next(10_000)
        for dex in Self.roamingLegendDex {
            roll -= roamingLegendChance(of: dex, johto: true)
            guard roll < 0 else { continue }
            guard let name = KantoSpecies.species(dexNumber: dex)?.name else { return nil }
            if let met = roamingLegends.first(where: { $0.name == name }) { return met }
            let window = localWildLevelRange
            var roamer = GamePokemon(species: name, level: max(Self.roamingLegendMinimumLevel, window.lowerBound + random.next(window.count)))
            let ivs = localWildIVs(random: &random)
            roamer.refreshLocalStats(random: &random, initialIVs: ivs)
            if !serverAuthority, activitySyncVersion == 0, LocalWildEncounterPolicy.rollShiny(seed: seed) { roamer.shiny = true }
            roamingLegends.append(roamer)
            return roamer
        }
        return nil
    }

    /// HGSS `ov02_BattleExit_HandleRoamerAction`: a caught roamer is gone, a fainted one is removed (the app brings it
    /// back healed at the first-meeting chance; HGSS recreates it after the Elite Four), otherwise HP and status stay.
    mutating func settleRoamingLegend(after ended: BattleState) {
        guard ended.gym == nil, let index = roamingLegends.firstIndex(where: { $0.id == ended.wild.id }) else { return }
        let caught = KantoSpecies.species(named: ended.wild.name).map { wildCaughtUniqueSpecies.contains($0.dexNumber) } ?? false
        if caught || ended.wild.hp == 0 { roamingLegends.remove(at: index); return }
        roamingLegends[index].hp = ended.wild.hp
        roamingLegends[index].status = ended.wild.status
    }
}
