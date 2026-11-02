import Foundation

public struct TokenUsageSnapshot: Codable, Equatable, Sendable {
    public let claudeTokens: Int
    public let codexTokens: Int

    public init(claudeTokens: Int = 0, codexTokens: Int = 0) {
        self.claudeTokens = claudeTokens
        self.codexTokens = codexTokens
    }

    public var totalTokens: Int {
        claudeTokens + codexTokens
    }
}
