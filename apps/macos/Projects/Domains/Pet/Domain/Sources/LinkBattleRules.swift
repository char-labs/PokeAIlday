import Foundation

/// Nearby-battle rules (spec 2026-11-28-local-network-battle): the level rule, the party size and the healed copies.
public enum LinkBattleRule: String, Codable, Sendable { case single, flat }

public enum LinkBattleSize: String, Codable, Sendable {
    case three, six, free

    /// How many Pokémon a player may enter from the party.
    public func allowsEntry(count: Int) -> Bool {
        switch self {
        case .three: count == 3
        case .six: count == 6
        case .free: (1...6).contains(count)
        }
    }

    /// Whether a party of `count` can take part under this size at all.
    public func allowsParty(count: Int) -> Bool {
        switch self {
        case .three: count >= 3
        case .six: count == 6
        case .free: count >= 1
        }
    }
}

public enum LinkBattleParty {
    /// The flat rule's level (battle_setup.c): only Pokémon above it are lowered.
    static let flatLevel = 50

    /// Healed battle copies of `party`, or nil when any Pokémon breaks the game's rules or the party is empty.
    /// The save is never touched. Verification runs at the real level first; flat lowers the level afterwards,
    /// so a move learned after Lv.50 stays (moves are left as they are).
    public static func prepared(_ party: [GamePokemon], rule: LinkBattleRule) -> [GamePokemon]? {
        guard !party.isEmpty else { return nil }
        var result: [GamePokemon] = []
        for original in party {
            var pet = original
            // Battle-only state never travels, as on the trade path.
            pet.battleSubstitute = nil; pet.battleVanished = nil; pet.battleTypes = nil; pet.battleSpeciesName = nil; pet.battleGender = nil
            pet.temporaryBattleForm = nil
            guard var copy = PokemonLegality.verified(pet) else { return nil }
            if rule == .flat, copy.progression.profile.level > flatLevel {
                let moves = copy.moves
                // Normalized experience is 100 per level, as everywhere else in the game.
                copy.progression = PetProgression(profile: PetProfile(speciesName: copy.name, level: flatLevel, experience: flatLevel * 100))
                var random = LocalBattleRandom(state: 0)
                copy.refreshLocalStats(random: &random)
                copy.moves = moves
            }
            copy.status = nil
            copy.hp = copy.maxHP
            for index in copy.moves.indices { copy.moves[index].pp = copy.moves[index].maxPP }
            result.append(copy)
        }
        return result
    }
}

/// Why a nearby battle cannot start. The same tasks as `TradeRejection`, worded for battling.
public enum LinkBattleBlocker: Equatable, Sendable {
    case localAdventureRequired, noTrainerCard, battleInProgress, capturePending, evolutionPending, nicknamePending, learningPending

    public var message: String {
        switch self {
        case .noTrainerCard: L10n.t("트레이너 카드를 먼저 만들어 주세요.")
        case .localAdventureRequired: L10n.t("대전은 로컬 모험에서 쓸 수 있어요.")
        case .battleInProgress: L10n.t("배틀 중이에요.\n배틀을 마친 뒤 대전해 주세요.")
        case .capturePending: L10n.t("방금 포켓몬을 잡았어요.\n함께할 포켓몬을 골라 주세요.")
        case .evolutionPending: L10n.t("진화할 포켓몬이 있어요.\n진화 화면을 먼저 마쳐 주세요.")
        case .nicknamePending: L10n.t("잡은 포켓몬에게\n별명을 줄지 먼저 골라 주세요.")
        case .learningPending: L10n.t("새로 배울 기술이 있어요.\n기술 배우기를 먼저 마쳐 주세요.")
        }
    }
}

extension TrainerGame {
    /// The first outstanding task is the one shown. A wild encounter that is only waiting does not block.
    public var linkBattleBlocker: LinkBattleBlocker? {
        switch tradeBlock {
        case .localAdventureRequired: return .localAdventureRequired
        case .noTrainerCard: return .noTrainerCard
        case .battleInProgress: return .battleInProgress
        case .capturePending: return .capturePending
        case .nicknamePending: return .nicknamePending
        case .evolutionPending: return .evolutionPending
        default: break
        }
        return pokemon.contains { !($0.learning?.pending.isEmpty ?? true) } ? .learningPending : nil
    }
}
