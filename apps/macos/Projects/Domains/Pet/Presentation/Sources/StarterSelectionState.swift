import PetDomain
import Foundation

/// Presentation only. No Pokemon is created until the final confirmation is accepted.
/// With one region (Johto off) the screen is the three-Kanto case as before; with two it starts on the case choice
/// (spec 2026-12-18-starter-briefcase-redesign).
struct StarterSelectionState: Equatable {
    enum Phase: Equatable { case choosingCase, opening, choosing, closing, preview, submitting }
    struct Candidate: Equatable {
        let species: String
        let types: [String]
        let dex: Int
        var name: String { PokemonDisplayName.name(for: species) }
        var type: String { types.compactMap(PokemonTypeName.name(for:)).joined(separator: " · ") }
        var classification: String {
            switch species {
            case "Bulbasaur": L10n.t("씨앗포켓몬")
            case "Charmander": L10n.t("도롱뇽포켓몬")
            case "Squirtle": L10n.t("꼬마거북포켓몬")
            case "Chikorita": L10n.t("잎사귀포켓몬")
            case "Cyndaquil": L10n.t("불쥐포켓몬")
            case "Totodile": L10n.t("큰턱포켓몬")
            default: L10n.t("포켓몬")
            }
        }
    }
    static let candidates = [
        Candidate(species: "Bulbasaur", types: ["grass", "poison"], dex: 1),
        Candidate(species: "Charmander", types: ["fire"], dex: 4),
        Candidate(species: "Squirtle", types: ["water"], dex: 7)
    ]
    static let johtoCandidates = [
        Candidate(species: "Chikorita", types: ["grass"], dex: 152),
        Candidate(species: "Cyndaquil", types: ["fire"], dex: 155),
        Candidate(species: "Totodile", types: ["water"], dex: 158)
    ]
    static func candidates(for region: StarterRegion) -> [Candidate] { region == .kanto ? candidates : johtoCandidates }

    let regions: [StarterRegion]
    private(set) var regionIndex = 0
    private(set) var index = 0
    private(set) var phase: Phase
    private(set) var previewedAt: TimeInterval = 0
    private(set) var confirmationIndex = 0
    /// When the case began opening or closing (system uptime); the scene plays from here.
    private(set) var transitionStartedAt: TimeInterval = 0

    init(johto: Bool = JohtoRelease.isEnabled) {
        regions = StarterRegion.choosable(johto: johto)
        phase = regions.count > 1 ? .choosingCase : .choosing
    }

    var hasCases: Bool { regions.count > 1 }
    var region: StarterRegion { regions[min(regionIndex, regions.count - 1)] }
    var candidate: Candidate { Self.candidates(for: region)[index] }

    mutating func moveCase(to index: Int) {
        guard phase == .choosingCase else { return }
        let next = min(regions.count - 1, max(0, index))
        if next != regionIndex { self.index = 0 }
        regionIndex = next
    }
    mutating func openCase(at time: TimeInterval) {
        guard phase == .choosingCase else { return }
        phase = .opening
        transitionStartedAt = time
    }
    /// Esc, the mouse 돌아가기 and the menu key inside the case: the lid closes back to the case choice.
    mutating func closeCase(at time: TimeInterval) {
        guard hasCases, phase == .choosing else { return }
        phase = .closing
        transitionStartedAt = time
    }
    /// Enter during the opening or closing: straight to its last frame.
    mutating func skipTransition() {
        if phase == .opening { phase = .choosing }
        if phase == .closing { phase = .choosingCase }
    }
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
    /// The panel closed: it opens again on the first screen with the same case and ball under the cursor.
    mutating func reopen() {
        phase = hasCases ? .choosingCase : .choosing
        confirmationIndex = 0
        previewedAt = 0
    }
    /// Keeps only the cursor of another state (the panel remembers it between openings).
    mutating func remember(_ other: StarterSelectionState) {
        guard other.regions == regions else { return }
        regionIndex = other.regionIndex
        index = other.index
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
