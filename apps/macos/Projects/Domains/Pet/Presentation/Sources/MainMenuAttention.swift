import PetDomain

/// Current actionable state, not another independently persisted unread count.
struct MainMenuAttention {
    let battleBadge: String?
    let learningCount: Int
    let evolutionCount: Int
    let learningTarget: GamePokemon?

    init(game: TrainerGame, steps: [LocalBattleStep] = [], hasRemoteBattle: Bool = false) {
        let battleLearning = steps.filter { $0.learningMove != nil }
        func belongsToBattle(_ move: GameMove, pokemon: GamePokemon) -> Bool {
            battleLearning.contains { $0.experienceRecipient?.id == pokemon.id && $0.learningMove?.moveId == move.moveId }
        }
        let learners = game.pokemon.filter { pet in
            pet.learning?.pending.contains { !belongsToBattle($0, pokemon: pet) } == true
        }
        learningTarget = learners.first
        learningCount = learners.reduce(0) { count, pet in
            count + (pet.learning?.pending.filter { !belongsToBattle($0, pokemon: pet) }.count ?? 0)
        }
        evolutionCount = game.pokemon.filter { $0.progression.pendingEvolution != nil }.count
        if !battleLearning.isEmpty { battleBadge = "기술 습득" }
        else if game.battle != nil || !steps.isEmpty || hasRemoteBattle { battleBadge = "진행 중" }
        else if game.pendingEncounter != nil { battleBadge = "새 출현" }
        else { battleBadge = nil }
    }

    var pokemonBadges: [String] {
        (learningCount > 0 ? ["기술 \(learningCount)"] : []) + (evolutionCount > 0 ? ["진화"] : [])
    }

    var prompt: String {
        var items: [String] = []
        if let battleBadge {
            items.append(battleBadge == "새 출현" ? "야생 출현" : battleBadge == "기술 습득" ? "배틀 기술 습득" : "배틀 진행 중")
        }
        if learningCount > 0 { items.append("배울 기술 \(learningCount)개") }
        if evolutionCount > 0 { items.append("진화 대기") }
        return items.isEmpty ? "무엇을 할까요?" : items.joined(separator: " · ")
    }
}
