import Foundation
import PetDomain
import PetPresentation

extension TokenUsageStore {
    func recordAppEvent(_ event: AnalyticsEvent) { analytics.record(event) }

    func recordDisplay(_ display: AnalyticsDisplay) {
        guard isLocalOnly else { return }
        let items = displayTracker.resolve(display, game: game)
        let keys = items.compactMap { item -> String? in if case let .marker(key, _) = item { return key }; return nil }
        let consumed = consumeAnalyticsMarkers(keys)
        for item in items {
            switch item {
            case let .event(event): analytics.record(event)
            case let .marker(key, event): if let id = consumed[key] { analytics.record(event(id)) }
            }
        }
    }

    /// Removes first-display markers with one save; returns only the markers that were saved as removed.
    private func consumeAnalyticsMarkers(_ keys: [String]) -> [String: UUID] {
        guard !keys.isEmpty, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, let localSave else { return [:] }
        var next = game
        var consumed: [String: UUID] = [:]
        for key in keys { consumed[key] = next.consumeAnalyticsMilestone(key: key) }
        guard !consumed.isEmpty else { return [:] }
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            game = next
            return consumed
        } catch {
            recordSaveResult(error)
            return [:]
        }
    }
}
