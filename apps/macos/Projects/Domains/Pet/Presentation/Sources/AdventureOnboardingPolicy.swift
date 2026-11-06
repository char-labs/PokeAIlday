import Foundation

public enum AdventureOnboardingPolicy {
    public static func canStart(hasPokemon: Bool, busy: Bool, conflict: Bool, requiresReview: Bool) -> Bool {
        !hasPokemon && !busy && !conflict && !requiresReview
    }

    public static func guideID(storedID: String?, ownedIDs: [UUID]) -> UUID? {
        guard let storedID, let id = UUID(uuidString: storedID), ownedIDs.contains(id) else { return nil }
        return id
    }
}
