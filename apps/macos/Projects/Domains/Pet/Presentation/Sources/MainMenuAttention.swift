import PetDomain

/// Current actionable state, not another independently persisted unread count.
struct MainMenuAttention {
    let battleBadge: String?
    let learningCount: Int
    let learningTarget: GamePokemon?
    let learningAfterBattle: String?
    /// The waiting encounter's trainer class, which the menu names instead of a wild Pokémon.
    let encounterTrainerName: String?

    init(game: TrainerGame, steps: [LocalBattleStep] = [], hasRemoteBattle: Bool = false, canPresentMoveLearning: Bool = true) {
        let battleLearning = steps.filter { $0.learningMove != nil }
        func belongsToBattle(_ move: GameMove, pokemon: GamePokemon) -> Bool {
            battleLearning.contains { $0.experienceRecipient?.id == pokemon.id && $0.learningMove?.moveId == move.moveId }
        }
        let learners = game.pokemon.filter { pet in
            pet.learning?.pending.contains { !belongsToBattle($0, pokemon: pet) } == true
        }
        learningTarget = learners.first
        encounterTrainerName = game.pendingEncounter?.trainer?.trainerClass?.name
        learningCount = learners.reduce(0) { count, pet in
            count + (pet.learning?.pending.filter { !belongsToBattle($0, pokemon: pet) }.count ?? 0)
        }
        let battleInProgress = game.battle != nil || !steps.isEmpty || hasRemoteBattle
        learningAfterBattle = learningCount > 0 && battleInProgress && !canPresentMoveLearning
            ? L10n.t("배틀 후 기술을 배울 수 있어요.") : nil
        if !battleLearning.isEmpty { battleBadge = L10n.t("기술 습득") }
        else if battleInProgress { battleBadge = L10n.t("진행 중") }
        else if game.pendingEncounter != nil { battleBadge = L10n.t("새 출현") }
        else { battleBadge = nil }
    }

    var pokemonBadges: [String] {
        learningCount > 0 ? [L10n.t("기술 {learningCount}", ["learningCount": "\(learningCount)"])] : []
    }

    var prompt: String {
        if let learningAfterBattle { return learningAfterBattle }
        var items: [String] = []
        if let battleBadge {
            // msg_0197_00970 breaks the line for the battle box; the menu line is one row.
            let appeared = encounterTrainerName.map { L10n.t("{name|이/가} 승부를 걸어왔다!", ["name": $0]).replacingOccurrences(of: "\n", with: " ") }
                ?? L10n.t("야생 포켓몬이 출현했다!")
            items.append(battleBadge == L10n.t("새 출현") ? appeared : battleBadge == L10n.t("기술 습득") ? L10n.t("배틀 기술 습득") : L10n.t("배틀 진행 중"))
        }
        if learningCount > 0 { items.append(L10n.t("배울 기술 {learningCount}개", ["learningCount": "\(learningCount)"])) }
        return items.isEmpty ? L10n.t("무엇을 할까요?") : items.joined(separator: " · ")
    }
}
