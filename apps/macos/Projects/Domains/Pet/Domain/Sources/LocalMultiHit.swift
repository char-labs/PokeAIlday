/// Moves that strike several times and end with HGSS's "Hit N time(s)!" line. Recognised by the local
/// handler or by the HGSS move effect, so Arm Thrust (effect 30), Triple Kick (105) and Beat Up (155)
/// follow the same reporting if they are ever added to the local battle catalog.
enum LocalMultiHit: Equatable {
    /// Double Kick, Bonemerang, Double Hit, Twineedle.
    case twice
    /// Fury Attack and the other 2-5 hit moves.
    case twoToFive
    /// Up to three kicks at 1x, 2x and 3x power, each later kick with its own accuracy check.
    case tripleKick
    /// One hit per healthy party member in HGSS. The local engine resolves a turn without the party,
    /// so it makes the user's own hit only.
    case beatUp

    init?(handler: String, effectId: Int?) {
        switch (handler, effectId) {
        case ("double", _), (_, 45), (_, 78): self = .twice
        case ("multi", _), (_, 30): self = .twoToFive
        case (_, 105): self = .tripleKick
        case (_, 155): self = .beatUp
        default: return nil
        }
    }
}

extension LocalMultiHit {
    /// One Beat Up striker: `TrainerGame.prepareLocalBattleContext` stores each as `beat-up-<n>` = dex × 1000 + level
    /// in party order, and `beat-up-user` = the user's place among them.
    struct BeatUpMember {
        let dexNumber: Int
        let level: Int
        let name: String

        /// BtlCmd_BeatUp: base Attack × power × (level × 2 / 5 + 2) / the target's base Defense / 50 + 2, then the
        /// critical multiplier and ApplyDamageRange (85–100%); no type chart, STAB, ability or item.
        func damage(power: Int, target: GamePokemon, critical: Double, random: inout LocalBattleRandom) -> Int {
            func base(_ dex: Int?, _ stat: Int) -> Int {
                LocalBattleCatalog.stats.species.first { $0.dexNumber == dex }?.baseStats[stat] ?? 1
            }
            let defense = max(1, base(KantoSpecies.species(named: target.battleAppearanceName)?.dexNumber, 2))
            let raw = base(dexNumber, 1) * power * (level * 2 / 5 + 2) / defense / 50 + 2
            return max(1, Int(Double(raw) * critical) * (100 - random.next(16)) / 100)
        }
    }

    /// HGSS counts every party member with HP, no status and no egg, and always the user. Without a stored party
    /// (a wild Pokémon) the user strikes alone.
    static func beatUpParty(user: GamePokemon, conditions: [String: Int]) -> [BeatUpMember] {
        let stored = (0..<6).compactMap { conditions["beat-up-\($0)"] }
        let userDex = KantoSpecies.species(named: user.name)?.dexNumber ?? 0
        let userEntry = BeatUpMember(dexNumber: userDex, level: user.progression.profile.level, name: PokemonDisplayName.name(of: user))
        guard !stored.isEmpty else { return [userEntry] }
        return stored.enumerated().map { index, value in
            if index == conditions["beat-up-user"] { return userEntry }
            let dex = value / 1000
            let species = KantoSpecies.species(dexNumber: dex)?.name ?? ""
            return BeatUpMember(dexNumber: dex, level: value % 1000, name: PokemonDisplayName.name(for: species))
        }
    }
}
