import PetDomain

/// Completion pages are produced from the committed move change, never a button intent.
public enum MoveLearningReceipt {
    public static func messages(pokemon: String, previous: [GameMove], current: [GameMove]) -> [String] {
        let oldNames = Set(previous.map(\.name))
        let newNames = Set(current.map(\.name))
        let added = current.filter { !oldNames.contains($0.name) }
        guard !added.isEmpty else { return [] }
        let forgotten = previous.filter { !newNames.contains($0.name) }
        let subject = LearningText.subject(pokemon)
        var pages: [String] = []
        if !forgotten.isEmpty {
            pages.append("1, 2, ... 짠!")
            pages += forgotten.map { "\(subject)\n\(LearningText.object(MoveDisplayName.name(for: $0))) 잊었다!" }
            pages.append("그리고...")
        }
        pages += added.map { "\(subject)\n\(LearningText.object(MoveDisplayName.name(for: $0))) 배웠다!" }
        return pages
    }
}
