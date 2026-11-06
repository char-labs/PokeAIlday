import Foundation

/// Presentation only. No Pokemon is created until the final confirmation is accepted.
struct StarterSelectionState: Equatable {
    enum Phase: Equatable { case choosing, preview, submitting }
    struct Candidate: Equatable {
        let species: String
        let name: String
        let type: String
        let dex: Int
        var classification: String {
            switch species {
            case "Bulbasaur": "씨앗포켓몬"
            case "Charmander": "도롱뇽포켓몬"
            case "Squirtle": "꼬마거북포켓몬"
            default: "포켓몬"
            }
        }
    }
    static let candidates = [
        Candidate(species: "Bulbasaur", name: "이상해씨", type: "풀 · 독", dex: 1),
        Candidate(species: "Charmander", name: "파이리", type: "불꽃", dex: 4),
        Candidate(species: "Squirtle", name: "꼬부기", type: "물", dex: 7)
    ]
    private(set) var index = 0
    private(set) var phase: Phase = .choosing
    private(set) var previewedAt: TimeInterval = 0
    private(set) var confirmationIndex = 0
    var candidate: Candidate { Self.candidates[index] }

    mutating func move(to index: Int) {
        guard phase == .choosing else { return }
        self.index = min(2, max(0, index))
    }
    mutating func preview(at time: TimeInterval) {
        guard phase == .choosing else { return }
        phase = .preview
        confirmationIndex = 0
        previewedAt = time
    }
    mutating func back() {
        guard phase == .preview else { return }
        phase = .choosing
    }
    mutating func moveConfirmation(to index: Int) {
        guard phase == .preview else { return }
        confirmationIndex = min(1, max(0, index))
    }
    func canConfirm(at time: TimeInterval) -> Bool {
        phase == .preview && time.isFinite && time - previewedAt >= 0.5
    }
    mutating func reopen() {
        phase = .choosing
        confirmationIndex = 0
        previewedAt = 0
    }
    mutating func confirm(at time: TimeInterval) -> String? {
        // Separate deliberate confirmation from a double click/second Enter.
        guard canConfirm(at: time) else { return nil }
        phase = .submitting
        return candidate.species
    }
    mutating func rejected() {
        guard phase == .submitting else { return }
        phase = .preview
    }
}
