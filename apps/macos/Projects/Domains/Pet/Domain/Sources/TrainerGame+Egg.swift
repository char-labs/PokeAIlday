import Foundation

/// Johto stage 6 (spec 2026-12-17-johto-generation section 9): an egg from the Lounge that hatches with work tokens.
/// Kept apart from `TrainerGame.pokemon`, so it never leads, battles, trades or goes into a box.
public struct GameEgg: Codable, Equatable, Sendable {
    /// App decision 2026-12-20 (3,000 from 2026-12-19, hatched too soon): each original egg cycle is 10,000 effective
    /// tokens (a wild encounter is 30,000). An egg received before keeps its remaining tokens.
    static let tokensPerCycle = 10_000

    public let id: UUID
    public let dexNumber: Int
    public internal(set) var remainingTokens: Int
    public let receivedAt: Date

    init(dexNumber: Int, receivedAt: Date, id: UUID = UUID()) {
        self.id = id
        self.dexNumber = dexNumber
        self.receivedAt = receivedAt
        remainingTokens = Self.cycles(of: dexNumber) * Self.tokensPerCycle
    }

    /// `personal.json` egg cycles of the eight babies.
    static func cycles(of dexNumber: Int) -> Int { [172, 173, 174, 175].contains(dexNumber) ? 10 : 25 }

    public var isReadyToHatch: Bool { remainingTokens == 0 }
    var remainingCycles: Int { (remainingTokens + Self.tokensPerCycle - 1) / Self.tokensPerCycle }

    /// HGSS `FormatEggWatch` (msg_0302 105-108), chosen by the cycles left.
    public enum Watch: Equatable, Sendable {
        case soon, close, notClose, long

        public var line: String {
            switch self {
            case .soon: L10n.t("안에서 소리가 들린다!\n곧 태어날 것 같다!")
            case .close: L10n.t("가끔 움직인다.\n태어날 때가\n가까운 것 같다.")
            case .notClose: L10n.t("무엇이 태어날까?\n아직 태어나려면\n멀었다.")
            case .long: L10n.t("태어나려면 아직\n시간이 오래\n걸릴 것 같다.")
            }
        }
    }

    public var watch: Watch {
        switch remainingCycles {
        case ...5: .soon
        case ...10: .close
        case ...40: .notClose
        default: .long
        }
    }
}

/// What the Lounge egg keeper says.
public enum EggOffer: Equatable, Sendable { case ready, needsBadges, holding, partyFull, unavailable }

public extension TrainerGame {
    /// Party slots left for Pokémon: the egg takes one.
    var partyRoom: Int { Self.maximumPokemonCount - (egg == nil ? 0 : 1) }

    /// App decision (plan 2026-12-19): from the third Kanto badge, the same badge as the wild babies; one egg at a time.
    func canReceiveEgg(johto: Bool = JohtoRelease.isEnabled) -> Bool {
        johto && !serverAuthority && egg == nil && battle == nil && earnedGymBadges.count >= 3 && pokemon.count < partyRoom
    }

    func eggOffer(johto: Bool = JohtoRelease.isEnabled) -> EggOffer {
        if !johto || serverAuthority { return .unavailable }
        if egg != nil { return .holding }
        if earnedGymBadges.count < 3 { return .needsBadges }
        return pokemon.count < partyRoom ? .ready : .partyFull
    }

    @discardableResult
    mutating func receiveEgg(seed: UInt64 = UInt64.random(in: .min ... .max), now: Date = Date(),
                             johto: Bool = JohtoRelease.isEnabled) -> Bool {
        guard canReceiveEgg(johto: johto) else { return false }
        var random = LocalBattleRandom(state: seed)
        let babies = LocalWildEncounterPolicy.babies.sorted()
        egg = GameEgg(dexNumber: babies[random.next(babies.count)], receivedAt: now)
        return true
    }

    /// The hatch scene's end: the baby takes the egg's place at the end of the party.
    @discardableResult
    mutating func hatchEgg(seed: UInt64 = UInt64.random(in: .min ... .max)) -> GamePokemon? {
        guard let egg, egg.isReadyToHatch, battle == nil,
              let species = LocalBattleCatalog.stats.species.first(where: { $0.dexNumber == egg.dexNumber }) else { return nil }
        var baby = GamePokemon(species: species.name, level: 1)
        var random = LocalBattleRandom(state: seed)
        baby.refreshLocalStats(random: &random, initialIVs: localWildIVs(random: &random))
        if LocalWildEncounterPolicy.rollShiny(seed: seed) { baby.shiny = true }
        baby.progression.friendship = 120 // `get_egg.c`: a hatched Pokémon starts at 120
        baby.captureBall = .pokeBall
        baby.hp = baby.maxHP
        self.egg = nil
        pokemon.append(baby)
        nicknameOfferID = baby.id
        if !caughtSpecies.contains(egg.dexNumber) { caughtSpecies.append(egg.dexNumber) }
        return baby
    }
}

extension TrainerGame {
    /// Tokens since the last scan, like `countCenterHealTokens`; `processedTokens` is the high-water mark.
    mutating func countEggTokens(upTo total: Int) {
        guard egg != nil, total > processedTokens, processedTokens >= 0 else { return }
        egg!.remainingTokens = max(0, egg!.remainingTokens - (total - processedTokens))
    }
}
