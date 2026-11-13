import PetDomain

/// Completion pages are produced from the committed move change, never a button intent.
public enum MoveLearningReceipt {
    public static func messages(pokemon: String, previous: [GameMove], current: [GameMove]) -> [String] {
        let oldNames = Set(previous.map(\.name))
        let newNames = Set(current.map(\.name))
        let added = current.filter { !oldNames.contains($0.name) }
        guard !added.isEmpty else { return [] }
        let forgotten = previous.filter { !newNames.contains($0.name) }
        var pages: [String] = []
        if !forgotten.isEmpty {
            pages.append(L10n.t("1, 2, ... 짠!"))
            pages += forgotten.map { L10n.t("{pokemon|은/는}\n{move|을/를} 잊었다!", ["pokemon": pokemon, "move": MoveDisplayName.name(for: $0)]) }
            pages.append(L10n.t("그리고..."))
        }
        pages += added.map { L10n.t("{pokemon|은/는}\n{move|을/를} 배웠다!", ["pokemon": pokemon, "move": MoveDisplayName.name(for: $0)]) }
        return pages
    }
}
