import Foundation

/// An ordinary HGSS trainer class met through the encounter gauge (spec 2026-12-04-local-trainer-battles).
/// `local-trainers-v1.json` comes from `scripts/export-hgss-trainer-classes.py` at the pinned pret revision.
public struct LocalTrainerClass: Decodable, Equatable, Sendable {
    public let id: String
    /// HGSS trainer class number; front picture members are `trainerClass × 5` in NARC a/0/5/8.
    public let trainerClass: Int
    /// `sPrizeMoneyTbl` entry used by `CalcPrizeMoney`.
    public let prizeFactor: Int
    /// The first original trainer's English `TRMSG_LOSE` pages; the Korean line is the app's translation.
    let losePages: [String]
    /// Every original single-battle party of the class, Kanto species only, in party order.
    let parties: [[Int]]

    private struct Catalog: Decodable {
        let classes: [LocalTrainerClass]
        let speciesLowestTrainerLevel: [String: Int]
    }
    private static let catalog = try! BattleCatalogFile<Catalog>("local-trainers-v1").read()
    public static let all = catalog.classes
    public static let rulesVersion = "local-trainer-v1"
    /// App choice: after three wild encounters the fourth is a trainer.
    static let wildEncountersBeforeTrainer = 3
    static let maximumPartySize = 5
    /// App choice (user request 2026-12-04): a fourth Pokémon in 2 of 20 encounters, a fifth in 1 of 20.
    static func wantedPartySize(roll: Int) -> Int { roll == 0 ? 5 : roll < 3 ? 4 : 3 }
    static let partySizeRolls = 20

    /// Battle id shared by `GymChallenge.gymId`, the artwork manifest and the presentation.
    public var gymID: String { "trainer-\(id)" }
    public static func with(gymID: String) -> LocalTrainerClass? { all.first { $0.gymID == gymID } }

    /// Korean names from the Korean Pokémon wiki's trainer-class list; not checked against a Korean ROM.
    public var name: String {
        switch id {
        case "youngster": L10n.t("반바지 꼬마")
        case "lass": L10n.t("짧은 치마")
        case "camper": L10n.t("캠프보이")
        case "picnicker": L10n.t("피크닉걸")
        case "bug-catcher": L10n.t("곤충채집 소년")
        case "hiker": L10n.t("등산가")
        case "fisherman": L10n.t("낚시꾼")
        case "black-belt": L10n.t("태권왕")
        case "psychic": L10n.t("초능력자")
        case "firebreather": L10n.t("불놀이꾼")
        case "biker": L10n.t("폭주족")
        case "ace-trainer-m", "ace-trainer-f": L10n.t("엘리트트레이너")
        default: L10n.t("새 조련사")
        }
    }

    /// Shown when the trainer walks back in after losing (HGSS BattleWin). English is `losePages`.
    public var losePagesText: [String] {
        switch id {
        case "youngster": [L10n.t("으윽…\n싸울 수 있는 포켓몬이 없어.")]
        case "lass": [L10n.t("아, 안 돼, 안 돼!")]
        case "camper": [L10n.t("흐음. 실망인걸.")]
        case "picnicker": [L10n.t("칫.\n진지해지기도 전에 져 버렸어!")]
        case "bug-catcher": [L10n.t("으아아앙…")]
        case "hiker": [L10n.t("오, 오, 오!")]
        case "fisherman": [L10n.t("풍덩!")]
        case "black-belt": [L10n.t("우와아악!")]
        case "psychic": [L10n.t("네 정신력이\n나보다 강하구나!")]
        case "firebreather": [L10n.t("날은 맑은데\n내 마음엔 비가 내려…")]
        case "biker": [L10n.t("미, 미안!")]
        case "ace-trainer-m": [L10n.t("이럴 수가!")]
        case "ace-trainer-f": [L10n.t("말도 안 돼! 믿을 수 없어!")]
        default: [L10n.t("끄아악!")]
        }
    }

    /// HGSS `CalcPrizeMoney` (last party member's level × 4 × the class's prize factor), doubled as an app choice
    /// so a trainer pays about what beating the same number of wild Pokémon would.
    func prize(lastLevel: Int) -> Int { lastLevel * 4 * prizeFactor * 2 }

    /// Base level for the class (spec item 7): two below the centre for factor 4, one below otherwise, one lower again
    /// for three or more Pokémon.
    static func baseLevel(center: Int, prizeFactor: Int, partySize: Int) -> Int {
        center - (prizeFactor <= 4 ? 2 : 1) - (partySize >= 3 ? 1 : 0)
    }

    /// Species before an evolution, from level, stone and trade evolutions.
    private static let prevolutions: [Int: Int] = {
        var result: [Int: Int] = [:]
        for species in KantoSpecies.catalog { if let next = species.evolution { result[next.targetDexNumber] = species.dexNumber } }
        for (from, to) in KantoSpecies.tradeEvolutions { result[to] = from }
        for table in KantoSpecies.stoneEvolutions.values { for (from, to) in table { result[to] = from } }
        return result
    }()

    /// The wild floor, raised to the lowest level the species has in any original trainer party (stone and trade
    /// evolutions have no level of their own: a Lv.5 Arcanine never appears).
    static func minimumLevel(_ dex: Int) -> Int {
        max(LocalBattleCatalog.encounters.species.first { $0.dexNumber == dex }?.minimumLevel ?? 1,
            catalog.speciesLowestTrainerLevel[String(dex)] ?? 1)
    }

    /// The species at its evolution stage for `level` (spec item 8): back to a pre-evolution while the level is under the
    /// species' minimum level, then forward along level evolutions. Nil when even the first stage is too high.
    static func stage(of dex: Int, at level: Int) -> Int? {
        var dex = dex
        while level < minimumLevel(dex) {
            guard let previous = prevolutions[dex] else { return nil }
            dex = previous
        }
        while let next = KantoSpecies.species(dexNumber: dex)?.evolution, level >= next.minimumLevel,
              level >= minimumLevel(next.targetDexNumber) { dex = next.targetDexNumber }
        return dex
    }
}

extension TrainerGame {
    /// The trainer met on this encounter (spec items 5–9). Parties that leave nobody at the drawn levels are skipped.
    func localTrainerParty(_ trainer: LocalTrainerClass, random: inout LocalBattleRandom) -> [GamePokemon] {
        // Four or five only by the rare roll, from an original party that long; three or fewer otherwise.
        let longest = trainer.parties.map(\.count).max() ?? 1
        let limit = min(LocalTrainerClass.wantedPartySize(roll: random.next(LocalTrainerClass.partySizeRolls)),
                        max(1, pokemon.count), longest)
        let parties = limit > 3 ? trainer.parties.filter { $0.count >= limit } : trainer.parties
        let first = random.next(parties.count)
        for offset in parties.indices {
            let source = parties[(first + offset) % parties.count]
            let size = min(source.count, limit)
            let members = Array(source.prefix(size - 1)) + [source[source.count - 1]]
            let base = LocalTrainerClass.baseLevel(center: localLevelCenter, prizeFactor: trainer.prizeFactor, partySize: size)
            let party = members.enumerated().compactMap { index, dex -> GamePokemon? in
                let level = min(100, max(2, index == members.count - 1 ? base + 1 : base - random.next(2)))
                guard let stage = LocalTrainerClass.stage(of: dex, at: level),
                      let species = KantoSpecies.species(dexNumber: stage) else { return nil }
                var pet = GamePokemon(species: species.name, level: level)
                pet.progression.friendship = 255 // HGSS TrMon_FrustrationCheckAndSetFriendship
                let ivs = localWildIVs(random: &random)
                pet.refreshLocalStats(random: &random, initialIVs: ivs)
                pet.moves = GymLeaderParty.levelUpMoves(for: pet)
                return pet
            }
            if !party.isEmpty { return party }
        }
        return []
    }
}
