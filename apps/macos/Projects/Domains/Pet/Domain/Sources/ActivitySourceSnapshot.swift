import Foundation

/// Local cumulative credit cursor. Raw provider counters never enter the wire model.
public struct ActivitySourceSnapshot: Equatable, Sendable {
    public let sourceKey: String
    public let totalCredits: Int64
    public let requiresBaseline: Bool
    public let allowsInitialCredits: Bool

    public init(sourceKey: String, totalCredits: Int64, requiresBaseline: Bool = false, allowsInitialCredits: Bool = false) {
        self.sourceKey = sourceKey
        self.totalCredits = totalCredits
        self.requiresBaseline = requiresBaseline
        self.allowsInitialCredits = allowsInitialCredits
    }
}
