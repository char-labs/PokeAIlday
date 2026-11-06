import Foundation
import PetDomain
import Testing
@testable import TokenUsageTracking

@MainActor
struct TokenUsageScanTests {
    @Test func slowScanRejectsOverlappingRequestsAndCanRestart() async throws {
        let scan = TokenUsageScan()
        let release = DispatchSemaphore(value: 0)
        var delivered = 0
        let observation = TokenUsageObservation(snapshot: .init(claudeTokens: 1, codexTokens: 2), newlyObservedTokens: 3)
        #expect(scan.request(read: { release.wait(); return observation }, deliver: { _ in delivered += 1 }))
        for _ in 0..<10_000 {
            #expect(!scan.request(read: { observation }, deliver: { _ in delivered += 100 }))
        }
        release.signal()
        for _ in 0..<200 where scan.isRunning { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!scan.isRunning)
        #expect(delivered == 1)
        #expect(scan.request(read: { observation }, deliver: { _ in delivered += 1 }))
        for _ in 0..<200 where scan.isRunning { try await Task.sleep(for: .milliseconds(5)) }
        #expect(delivered == 2)
    }

    @Test func cancellationDiscardsResultButKeepsRunningReadOwned() async throws {
        let scan = TokenUsageScan()
        let release = DispatchSemaphore(value: 0)
        var delivered = false
        let observation = TokenUsageObservation(snapshot: .init(claudeTokens: 0, codexTokens: 0), newlyObservedTokens: 0)
        #expect(scan.request(read: { release.wait(); return observation }, deliver: { _ in delivered = true }))
        scan.cancel()
        #expect(scan.isRunning)
        #expect(!scan.request(read: { observation }, deliver: { _ in delivered = true }))
        release.signal()
        for _ in 0..<200 where scan.isRunning { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!scan.isRunning)
        #expect(!delivered)
        #expect(scan.request(read: { observation }, deliver: { _ in delivered = true }))
        for _ in 0..<200 where scan.isRunning { try await Task.sleep(for: .milliseconds(5)) }
        #expect(delivered)
    }
}
