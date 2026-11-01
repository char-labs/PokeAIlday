import Foundation
import PetDomain
import PetPresentation
import TokenUsageTracking

@MainActor
final class TokenUsageStore: TokenUsageViewState {
    @Published private(set) var snapshot = TokenUsageSnapshot()
    @Published private(set) var progression: PetProgression

    private let reader = LocalTokenUsageReader()
    private var refreshTask: Task<Void, Never>?

    private static let progressionKey = "pet-progression"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        progression = Self.loadProgression(from: defaults) ?? PetProgression(profile: .starter)
    }

    var petProfile: PetProfile {
        progression.profile
    }

    var pendingEvolution: PendingEvolution? {
        progression.pendingEvolution
    }

    func start() {
        guard refreshTask == nil else { return }

        refresh()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    private func refresh() {
        let reader = reader

        Task.detached { [weak self] in
            let snapshot = reader.readSnapshot()
            await MainActor.run {
                self?.apply(snapshot)
            }
        }
    }

    private func apply(_ snapshot: TokenUsageSnapshot) {
        self.snapshot = snapshot
        _ = progression.applyTotalTokenCount(snapshot.totalTokens)
        saveProgression()
    }

    func acceptPendingEvolution() {
        _ = progression.acceptPendingEvolution()
        saveProgression()
    }

    func cancelPendingEvolution() {
        _ = progression.cancelPendingEvolution()
        saveProgression()
    }

    private let defaults: UserDefaults

    private func saveProgression() {
        guard let data = try? JSONEncoder().encode(progression) else { return }
        defaults.set(data, forKey: Self.progressionKey)
    }

    private static func loadProgression(from defaults: UserDefaults) -> PetProgression? {
        guard let data = defaults.data(forKey: progressionKey) else { return nil }
        return try? JSONDecoder().decode(PetProgression.self, from: data)
    }
}
