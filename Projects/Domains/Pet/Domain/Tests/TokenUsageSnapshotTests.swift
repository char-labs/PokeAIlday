import Testing
@testable import PetDomain

struct TokenUsageSnapshotTests {
    @Test func totalTokensCombinesClaudeAndCodexUsage() {
        let snapshot = TokenUsageSnapshot(claudeTokens: 120, codexTokens: 80)

        #expect(snapshot.totalTokens == 200)
    }
}
