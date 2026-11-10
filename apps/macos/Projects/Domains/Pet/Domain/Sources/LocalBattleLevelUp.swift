/// The original GetExpTask displays increases, then totals, before learning moves.
public struct LocalBattleLevelUp: Equatable, Sendable {
    public let values: [Int]
    public let showsTotals: Bool

    init(pokemon: GamePokemon, level: Int, showsTotals: Bool) {
        func stats(at level: Int) -> [Int] {
            var snapshot = pokemon
            snapshot.restoreTemporaryBattleForm()
            snapshot.progression = PetProgression(profile: PetProfile(speciesName: snapshot.name, level: level, experience: level * 100))
            var random = LocalBattleRandom(state: 0)
            snapshot.refreshLocalStats(random: &random)
            return snapshot.serverStats?.values ?? []
        }
        let current = stats(at: level)
        values = showsTotals ? current : zip(current, stats(at: level - 1)).map { $0 - $1 }
        self.showsTotals = showsTotals
    }
}
