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
        await coordinator.check(force: true)
        #expect(checks == 2)
        #expect(coordinator.state.visible && coordinator.state.canInstall)
    }

    @Test func laterStaysClosedAfterRelaunchUntilANewerBuild() async {
        let storage = defaults()
        let first = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { [self] _ in
            policy(release: release())
        }
        await first.check()
        first.dismiss()
        let relaunched = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { [self] _ in
            policy(release: release())
        }
        await relaunched.check()
        #expect(!relaunched.state.visible)
        await relaunched.check(force: true)
        #expect(relaunched.state.visible)
        let newer = AppUpdateRelease(id: UUID(), version: "0.3.0", buildNumber: 3, minimumOSVersion: "14.0.0", architecture: "universal",
                                     artifactURL: URL(string: "https://updates.example.test/app.zip")!, artifactBytes: 100,
                                     sha256: String(repeating: "a", count: 64),
                                     edSignature: Data(repeating: 1, count: 64).base64EncodedString(), releaseNotes: "새 내용")
        let nextRelease = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { [self] _ in
            policy(release: newer)
        }
        await nextRelease.check()
        #expect(nextRelease.state.visible)
    }

    @Test func aNewBuildIsAnnouncedOnceAcrossRelaunchesAndAgainForANewerBuild() async {
        let storage = defaults()
        var target = release()
        var notices: [Int64] = []
        func coordinator() -> AppUpdateCoordinator {
            let made = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { [self] _ in
                policy(release: target)
            }
            made.announce = { notices.append($0.targetRelease!.buildNumber); return true }
            return made
        }
        let first = coordinator()
        await first.check()
        await first.check(force: true)
        await coordinator().check()
        #expect(notices == [2])
        target = AppUpdateRelease(id: UUID(), version: "0.3.0", buildNumber: 3, minimumOSVersion: "14.0.0", architecture: "universal",
                                  artifactURL: URL(string: "https://updates.example.test/app.zip")!, artifactBytes: 100,
                                  sha256: String(repeating: "a", count: 64),
                                  edSignature: Data(repeating: 1, count: 64).base64EncodedString(), releaseNotes: "새 내용")
        await coordinator().check()
        #expect(notices == [2, 3])
    }

    @Test func noAnnouncementForManualLaterOrOpenPanelChecks() async {
        var notices = 0
        func coordinator(_ storage: UserDefaults) -> AppUpdateCoordinator {
            let made = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock()) { [self] _ in
                policy(release: release())
            }
            made.announce = { _ in notices += 1; return true }
            return made
        }
        await coordinator(defaults()).check(force: true)
        let dismissed = defaults()
        let later = coordinator(dismissed)
        await later.check(force: true)
        later.dismiss()
        await coordinator(dismissed).check()
        let open = defaults()
        let withPanel = coordinator(open)
        withPanel.panelVisible = true
        await withPanel.check()
        await coordinator(open).check()
        #expect(notices == 0)
    }

    @Test func aNoticeWithoutPermissionIsTriedAgainOnTheNextCheck() async {
        let storage = defaults()
        var allowed = false
        var clock = Date(timeIntervalSince1970: 0)
        var notices = 0
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage,
                                               engine: UpdateEngineMock(), now: { clock }) { [self] _ in policy(release: release()) }
        coordinator.announce = { _ in if allowed { notices += 1 }; return allowed }
        await coordinator.check()
        #expect(notices == 0)
        allowed = true
        clock += AppUpdateCoordinator.staleInterval - 1
        await coordinator.checkIfStale()
        #expect(notices == 0)
        clock += 1
        await coordinator.checkIfStale()
        #expect(notices == 1)
        clock += AppUpdateCoordinator.staleInterval
        await coordinator.checkIfStale()
        #expect(notices == 1)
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

    @Test func cancellingAManualCheckThatJoinedAnAutomaticCheckKeepsItClosed() async {
        var pending: CheckedContinuation<AppUpdatePolicy, Never>?
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: UpdateEngineMock()) { _ in
            await withCheckedContinuation { pending = $0 }
        }
        let automatic = Task { await coordinator.check() }
        while pending == nil { await Task.yield() }
        let manual = Task { await coordinator.check(force: true) }
        for _ in 0..<200 where coordinator.state.stage != .checking { await Task.yield() }
        #expect(coordinator.state.visible && coordinator.state.stage == .checking)
        coordinator.dismiss()
        pending?.resume(returning: expected)
        await automatic.value; await manual.value
        #expect(!coordinator.state.visible)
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

    /// LATER is hidden while the update runs: downloading, checking the download or unpacking it.
    @Test func laterIsHiddenWhileTheUpdateRuns() async {
        let engine = UpdateEngineMock()
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine) { _ in expected }
        await coordinator.check()
        #expect(coordinator.state.canDismiss)
        coordinator.install(); engine.callbacks?.progress(1, 100)
        #expect(!coordinator.state.canDismiss)
        coordinator.dismiss()
        #expect(coordinator.state.visible && engine.cancels == 0)
        for stage in [AppUpdateDisplayState.Stage.validating, .extracting] {
            engine.callbacks?.stage(stage)
            #expect(!coordinator.state.canDismiss, "\(stage)")
            coordinator.dismiss()
            #expect(coordinator.state.visible, "\(stage)")
        }
    }

    /// Spec 2026-12-15-update-later-after-stall: a check or unpack that does not move on offers LATER, which cancels it.
    @Test func aStalledUnpackOffersLaterAndCancels() async throws {
        let engine = UpdateEngineMock()
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine,
                                               stallDelay: .milliseconds(200)) { _ in expected }
        await coordinator.check(); coordinator.install(); engine.callbacks?.progress(100, 100)
        engine.callbacks?.stage(.validating)
        try await Task.sleep(for: .milliseconds(100))
        engine.callbacks?.stage(.extracting)
        try await Task.sleep(for: .milliseconds(150))
        #expect(!coordinator.state.canDismiss)  // The validating timer does not carry into extracting.
        try await Task.sleep(for: .milliseconds(250))
        #expect(coordinator.state.canDismiss)
        coordinator.dismiss()
        #expect(!coordinator.state.visible && coordinator.state.stage == .available && engine.cancels == 1)
        await coordinator.check()
        #expect(!coordinator.state.visible)  // Remembered like any LATER.
    }

    /// A download that runs past the delay offers LATER again; pressing it cancels the download like CANCEL DOWNLOAD.
    @Test func aLongDownloadOffersLaterAndCancels() async throws {
        let engine = UpdateEngineMock()
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine,
                                               stallDelay: .milliseconds(200)) { _ in expected }
        await coordinator.check(); coordinator.install(); engine.callbacks?.progress(0, nil)
        try await Task.sleep(for: .milliseconds(100))
        engine.callbacks?.progress(40, 100)
        #expect(!coordinator.state.canDismiss)  // More bytes do not restart or end the wait.
        try await Task.sleep(for: .milliseconds(250))
        #expect(coordinator.state.canDismiss && coordinator.state.stage == .downloading)
        coordinator.dismiss()
        #expect(!coordinator.state.visible && coordinator.state.stage == .available && !coordinator.state.stalled && engine.cancels == 1)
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

    @Test func onAReadOnlyVolumeUpdateMovesTheAppInsteadOfStartingSparkle() async throws {
        let engine = UpdateEngineMock(), expected = policy(release: release())
        var moved = 0, quits = 0
        let box = Counter()
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: engine,
            relocation: AppRelocation(needed: true, perform: { box.increment() }, quit: { quits += 1 })) { _ in expected }
        var saved = 0
        coordinator.prepareForInstallation = { saved += 1 }
        await coordinator.check()
        #expect(coordinator.state.needsRelocation)
        coordinator.install()
        for _ in 0..<200 where quits == 0 { try await Task.sleep(for: .milliseconds(5)) }
        moved = box.value
        #expect(engine.starts == 0 && saved == 1 && moved == 1 && quits == 1)
    }

    @Test func theMovedCopyContinuesTheUpdateOnceAndAFailedMoveLeavesNothingToResume() async throws {
        let storage = defaults(), expected = policy(release: release())
        var quits = 0
        let original = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock(),
            relocation: AppRelocation(needed: true, perform: {}, quit: { quits += 1 })) { _ in expected }
        original.prepareForInstallation = {}
        await original.check(); original.install()
        for _ in 0..<200 where quits == 0 { try await Task.sleep(for: .milliseconds(5)) }
        let engine = UpdateEngineMock()
        var announced = 0
        func copy() -> AppUpdateCoordinator {
            let copy = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: engine,
                relocation: AppRelocation(needed: false, perform: {}, quit: {})) { _ in expected }
            copy.resumingInstallation = { announced += 1 }
            return copy
        }
        await copy().check()
        #expect(engine.starts == 1 && announced == 1)
        await copy().check()
        #expect(engine.starts == 1)

        let failing = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock(),
            relocation: AppRelocation(needed: true, perform: { throw AppRelocationFailure.copy }, quit: {})) { _ in expected }
        failing.prepareForInstallation = {}
        await failing.check(); failing.install()
        for _ in 0..<200 where failing.state.stage != .failed { try await Task.sleep(for: .milliseconds(5)) }
        await copy().check()
        #expect(engine.starts == 1)
    }

    @Test func aFailedMoveKeepsTheAppRunningAndNamesTheReason() async throws {
        let expected = policy(release: release())
        var quits = 0, resumed = 0
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: defaults(), engine: UpdateEngineMock(),
            relocation: AppRelocation(needed: true, perform: { throw AppRelocationFailure.existingNewer }, quit: { quits += 1 })) { _ in expected }
        coordinator.prepareForInstallation = {}
        coordinator.installationFailed = { resumed += 1 }
        await coordinator.check()
        coordinator.install()
        for _ in 0..<200 where coordinator.state.stage != .failed { try await Task.sleep(for: .milliseconds(5)) }
        #expect(coordinator.state.stage == .failed && coordinator.state.relocationFailure == "existingNewer")
        #expect(quits == 0 && resumed == 1 && coordinator.state.canInstall)
    }

    @Test(arguments: [false, true])
    func installedUpdateOpensOnlyAfterSaving(saveFails: Bool) async throws {
        let expected = policy(required: true, release: release())
        let installed = AppRelocation.InstalledApp(url: URL(fileURLWithPath: "/Applications/Pet.app"),
                                                  version: "0.2.0", build: 2)
        let engine = UpdateEngineMock(), launches = Counter(), moves = Counter()
        let storage = defaults()
        var saves = 0, quits = 0, resumes = 0
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: engine,
            relocation: AppRelocation(needed: true, perform: { moves.increment() }, quit: { quits += 1 },
                findInstalled: { minimum in minimum <= installed.build ? installed : nil },
                openInstalled: { candidate in
                    #expect(candidate == installed)
                    launches.increment()
                })) { _ in expected }
        coordinator.prepareForInstallation = {
            saves += 1
            if saveFails { throw AppUpdateFailure.localSaveFailed }
        }
        coordinator.installationFailed = { resumes += 1 }
        await coordinator.check()
        #expect(coordinator.state.installedVersion == "0.2.0")
        #expect(coordinator.state.canOpenInstalled && !coordinator.state.canInstall && coordinator.state.blocksGameplay)
        coordinator.install()
        #expect(moves.value == 0 && engine.starts == 0)
        coordinator.openInstalledApp(); coordinator.openInstalledApp()
        for _ in 0..<200 where quits == 0 && resumes == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(saves == 1)
        #expect(launches.value == (saveFails ? 0 : 1))
        #expect(quits == (saveFails ? 0 : 1))
        #expect(resumes == (saveFails ? 1 : 0))
        #expect(coordinator.state.stage == (saveFails ? .failed : .relaunched))
        #expect(storage.object(forKey: "app-update-resume-build") == nil)
    }

    @Test func anAppInstalledDuringRelocationBecomesTheOpenAction() async throws {
        let installed = AppRelocation.InstalledApp(url: URL(fileURLWithPath: "/Applications/Pet.app"),
                                                  version: "0.2.0", build: 2)
        let moves = Counter(), storage = defaults()
        var resumed = 0
        let expected = policy(release: release())
        let coordinator = AppUpdateCoordinator(identity: identity, configuration: config(), defaults: storage, engine: UpdateEngineMock(),
            relocation: AppRelocation(needed: true, perform: {
                moves.increment()
                throw AppRelocationFailure.existingNewer
            }, quit: { Issue.record("The running app must stay open until the user chooses Open Installed App.") },
                findInstalled: { _ in moves.value > 0 ? installed : nil })) { _ in expected }
        coordinator.prepareForInstallation = {}
        coordinator.installationFailed = { resumed += 1 }
        await coordinator.check()
        #expect(coordinator.state.canInstall)
        coordinator.install()
        for _ in 0..<200 where resumed == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(resumed == 1 && coordinator.state.visible)
        #expect(coordinator.state.canOpenInstalled && !coordinator.state.canInstall && coordinator.state.error == nil)
        #expect(storage.object(forKey: "app-update-resume-build") == nil)
    }

    @Test func installCopiesOnlyOverTheSameAppAndNeverOverANewerBuild() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("relocate-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        func app(_ folder: String, id: String, build: String) throws -> URL {
            let url = root.appendingPathComponent(folder).appendingPathComponent("Pet.app")
            try FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            try #require(NSDictionary(dictionary: ["CFBundleIdentifier": id, "CFBundleVersion": build, "CFBundleShortVersionString": "0.1.\(build)"])
                .write(to: url.appendingPathComponent("Contents/Info.plist"), atomically: true))
            return url
        }
        func build(_ url: URL) -> String? { NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String }
        let source = try app("dmg", id: "pet", build: "14"), target = root.appendingPathComponent("apps")
        #expect(throws: AppRelocationFailure.signature) { try AppRelocator.install(bundle: source, into: target, verify: { _ in false }) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
        let installed = try AppRelocator.install(bundle: source, into: target, verify: { _ in true })
        #expect(build(installed) == "14")
        let older = try app("old", id: "pet", build: "13")
        let initialTarget = root.appendingPathComponent("initial-apps")
        let firstInstall = try AppRelocator.firstLaunchDestination(from: source, folders: [], installFolder: initialTarget, verify: { _ in true })
        #expect(build(firstInstall) == "14")
        let reopened = try AppRelocator.firstLaunchDestination(from: older, folders: [initialTarget],
                                                               installFolder: initialTarget, verify: { _ in true })
        #expect(reopened.path == firstInstall.path)
        #expect(throws: AppRelocationFailure.existingNewer) {
            try AppRelocator.firstLaunchDestination(from: older, folders: [initialTarget],
                                                    installFolder: initialTarget, verify: { _ in false })
        }
        #expect(build(firstInstall) == "14")
        #expect(throws: AppRelocationFailure.existingNewer) { try AppRelocator.install(bundle: older, into: target, verify: { _ in true }) }
        let other = try app("other", id: "another", build: "20")
        #expect(throws: AppRelocationFailure.existingNewer) { try AppRelocator.install(bundle: other, into: target, verify: { _ in true }) }
        let newer = try app("new", id: "pet", build: "15")
        #expect(build(try AppRelocator.install(bundle: newer, into: target, verify: { _ in true })) == "15")
        #expect(AppRelocator.installedUpdate(from: source, minimumBuild: 16, folders: [target], verify: { _ in true }) == nil)
        #expect(AppRelocator.installedUpdate(from: source, minimumBuild: 15,
                                             folders: [other.deletingLastPathComponent(), target], verify: { _ in false }) == nil)
        let candidate = try #require(AppRelocator.installedUpdate(from: source, minimumBuild: 15,
            folders: [other.deletingLastPathComponent(), target], verify: { _ in true }))
        #expect(candidate.version == "0.1.15" && candidate.url == target.appendingPathComponent("Pet.app"))
        var scheduled: [URL] = []
        #expect(throws: AppRelocationFailure.signature) {
            try AppRelocator.openInstalledUpdate(candidate, from: source, verify: { _ in false }) { scheduled.append($0) }
        }
        #expect(scheduled.isEmpty)
        try AppRelocator.openInstalledUpdate(candidate, from: source, verify: { _ in true }) { scheduled.append($0) }
        #expect(scheduled == [candidate.url])
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path) == ["Pet.app"])
        #expect(!AppRelocator.isOnReadOnlyVolume(root) && AppRelocator.isOnReadOnlyVolume(URL(fileURLWithPath: "/System/Library")))
    }

    /// Users saw one "PokeAIlday" volume per past install left in Finder; a launch from Applications ejects every such DMG.
    @Test func launchEjectsOnlyMountedDiskImagesOfThisApp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("eject-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        func hdiutil(_ arguments: [String]) throws {
            let process = try Process.run(URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: arguments + ["-quiet"])
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        func mountedApp(_ name: String, id: String) throws -> URL {
            let folder = root.appendingPathComponent(name), mount = root.appendingPathComponent("\(name)-mount")
            let app = folder.appendingPathComponent("Pet.app/Contents")
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            try #require(NSDictionary(dictionary: ["CFBundleIdentifier": id, "CFBundleVersion": "1"])
                .write(to: app.appendingPathComponent("Info.plist"), atomically: true))
            let image = root.appendingPathComponent("\(name).dmg")
            try hdiutil(["create", "-srcfolder", folder.path, "-format", "UDZO", "-o", image.path])
            try hdiutil(["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, image.path])
            return mount
        }
        let old = try mountedApp("old", id: "pet"), current = try mountedApp("current", id: "pet")
        let other = try mountedApp("other", id: "another")
        defer { for mount in [old, current, other] { try? hdiutil(["detach", mount.path, "-force"]) } }
        let installed = root.appendingPathComponent("old")
        let volumes = AppRelocator.diskImageVolumes(holding: current.appendingPathComponent("Pet.app"),
                                                    volumes: [old, current, other, installed])
        #expect(volumes == [old, current])
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock(); private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
