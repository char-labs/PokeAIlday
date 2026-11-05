import Foundation
import PetDomain
import Testing
@testable import AppUpdates

@MainActor
private final class UpdateEngineMock: AppUpdateEngine {
    var starts = 0
    var cancels = 0
    var callbacks: AppUpdateCallbacks?
    func start(release: AppUpdateRelease, callbacks: AppUpdateCallbacks) throws { starts += 1; self.callbacks = callbacks }
    func cancel() { cancels += 1 }
    func ready() async {
        do { try await callbacks?.prepare() }
        catch { callbacks?.failed(error.localizedDescription) }
    }
}

@MainActor
struct AppUpdateCoordinatorTests {
    private let identity = AppUpdateIdentity(build: 1, version: "0.1.0", osVersion: "14.0.0", architecture: "arm64")
    private func release(url: String = "https://updates.example.test/app.zip") -> AppUpdateRelease {
        .init(id: UUID(), version: "0.2.0", buildNumber: 2, minimumOSVersion: "14.0.0", architecture: "universal",
              artifactURL: URL(string: url)!, artifactBytes: 100, sha256: String(repeating: "a", count: 64),
              edSignature: Data(repeating: 1, count: 64).base64EncodedString(), releaseNotes: "업데이트 내용")
    }
    private func config(enabled: Bool = true) -> AppUpdateConfiguration {
        .init(enabled: enabled, feedURL: URL(string: "https://updates.example.test/appcast.xml"),
              publicKey: Data(repeating: 1, count: 32).base64EncodedString(), artifactHosts: ["updates.example.test"])
    }
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "update-tests-\(UUID())")! }
    private func policy(required: Bool = false, release: AppUpdateRelease) -> AppUpdatePolicy {
        .init(decision: required ? .required : .optional, currentBuild: 1, minimumSupportedBuild: required ? 2 : 0,
              policyVersion: 1, targetRelease: release)
    }

    @Test func checksCoalesceAndOptionalDismissalDoesNotBlockTheGame() async {
        let expected = policy(release: release())
        var checks = 0
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: UpdateEngineMock()) { _ in
            checks += 1; await Task.yield(); return expected
        }
        async let one: Void = coordinator.check()
        async let two: Void = coordinator.check()
        _ = await (one, two)
        #expect(checks == 1)
        #expect(coordinator.state.visible && !coordinator.state.blocksGameplay)
        coordinator.dismiss()
        #expect(!coordinator.state.visible)
        await coordinator.check()
        #expect(checks == 1)
    }

    @Test func requiredPolicySurvivesRestartAndCheckFailure() async {
        let expected = policy(required: true, release: release())
        let storage = defaults()
        let first = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { _ in expected }
        await first.check()
        let restored = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { _ in throw AppUpdateFailure.invalidResponse }
        #expect(restored.state.blocksGameplay)
        await restored.check(force: true)
        restored.dismiss()
        #expect(restored.state.visible && restored.state.blocksGameplay && restored.state.stage == .failed)
    }

    @Test func actualProgressAndDurableSaveFailurePreventInstallation() async {
        let engine = UpdateEngineMock()
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine) { _ in expected }
        coordinator.prepareForInstallation = { throw AppUpdateFailure.localSaveFailed }
        await coordinator.check()
        coordinator.install(); coordinator.install()
        #expect(engine.starts == 1)
        engine.callbacks?.progress(30, 100)
        #expect(coordinator.state.progress == 0.3)
        engine.callbacks?.progress(35, nil)
        #expect(coordinator.state.progress == nil && coordinator.state.received == 35)
        await engine.ready()
        #expect(coordinator.state.stage == .failed && !coordinator.state.blocksGameplay)
    }

    @Test func validPreparationBlocksCommandsUntilTheEngineRelaunches() async {
        let engine = UpdateEngineMock()
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine) { _ in expected }
        var prepared = false
        coordinator.prepareForInstallation = { prepared = true }
        await coordinator.check(); coordinator.install(); await engine.ready()
        #expect(prepared && coordinator.state.stage == .installing && coordinator.state.blocksGameplay)
        coordinator.cancel()
        #expect(engine.cancels == 0)
    }

    @Test func disabledConfigurationAndUntrustedHostsNeverStartAnEngine() async {
        let engine = UpdateEngineMock()
        let expected = policy(release: release())
        let disabled = AppUpdateCoordinator(identity: identity, configuration: config(enabled: false), defaults: defaults(), engine: engine) { _ in expected }
        await disabled.check(); disabled.install()
        #expect(!disabled.state.canInstall && engine.starts == 0)
        let malicious = policy(release: release(url: "https://evil.test/app.zip"))
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine) { _ in malicious }
        await coordinator.check(); coordinator.install()
        #expect(coordinator.state.stage == .failed && engine.starts == 0)
    }

    @Test func downloadCancellationReturnsToAnOfferAndKeepsRequiredGate() async {
        let engine = UpdateEngineMock()
        let expected = policy(required: true, release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine) { _ in expected }
        await coordinator.check(); coordinator.install(); engine.callbacks?.progress(1, 100)
        coordinator.cancel()
        #expect(engine.cancels == 1 && coordinator.state.blocksGameplay && coordinator.state.stage == .available)
    }

    @Test func identityHeadersAndProgressBoundsAreExplicit() {
        var request = URLRequest(url: URL(string: "https://api.example.test")!)
        identity.apply(to: &request)
        #expect(request.value(forHTTPHeaderField: "X-PokeAIlday-Build") == "1")
        #expect(request.value(forHTTPHeaderField: "X-PokeAIlday-Architecture") == "arm64")
        var state = AppUpdateDisplayState()
        state.stage = .downloading; state.total = 0
        #expect(state.progress == nil)
        state.total = 10; state.received = 20
        #expect(state.progress == 1)
    }
    @Test func malformedUpgradeResponseStillBlocksAndStalePolicyCannotClearIt() async {
        let optional = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: UpdateEngineMock()) { _ in optional }
        coordinator.requireUpdate(from: Data("invalid".utf8))
        #expect(coordinator.state.blocksGameplay)
        let required = AppUpdatePolicy(decision: .required, currentBuild: 1, minimumSupportedBuild: 2,
                                       policyVersion: 5, targetRelease: release())
        coordinator.requireUpdate(from: try! JSONEncoder().encode(required))
        await coordinator.check(force: true)
        #expect(coordinator.state.blocksGameplay && coordinator.state.policy?.policyVersion == 5)
    }

}
