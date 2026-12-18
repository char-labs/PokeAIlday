import Combine
import Foundation
import PetDomain

@MainActor
public final class AppUpdateCoordinator: ObservableObject {
    public static let requiredNotification = Notification.Name("PokeAIlday.updateRequired")
    @Published public private(set) var state = AppUpdateDisplayState()
    public var prepareForInstallation: (() async throws -> Void)?
    public var installationFailed: (() -> Void)?
    /// Called just before the update the user started from a read-only volume continues in the moved copy.
    public var resumingInstallation: (() -> Void)?
    private let identity: AppUpdateIdentity
    private let configuration: AppUpdateConfiguration
    private let defaults: UserDefaults
    private let fetch: (AppUpdateIdentity) async throws -> AppUpdatePolicy
    private let engine: AppUpdateEngine
    private let relocation: AppRelocation
    private var installedApp: AppRelocation.InstalledApp?
    private var checkTask: Task<Void, Never>?
    private var checkID = UUID()
    private var nextCheck = Date.distantPast
    private var failures = 0
    /// How long a download, its check or the unpack may run before LATER comes back.
    private let stallDelay: Duration
    private var stallID = UUID()
    /// The optional build the user chose "later" for; kept across launches so it asks once per new build.
    private var dismissedBuild: Int64? {
        get { defaults.object(forKey: Self.dismissedKey) as? Int64 }
        set { defaults.set(newValue, forKey: Self.dismissedKey) }
    }
    private var observer: AnyCancellable?
    /// Sends the macOS "new version" notice; false when it could not (no permission), so a later check tries again.
    public var announce: ((AppUpdatePolicy) async -> Bool)?
    /// The game panel is open, so the in-panel notice is already in view and no macOS notice is sent.
    public var panelVisible = false
    /// How long after the last successful check a running app checks again (spec 2026-12-18-update-available-notification).
    public static let staleInterval: TimeInterval = 6 * 3600
    private let now: () -> Date
    private var lastSuccess: Date?
    private var notifiedBuild: Int64? {
        get { defaults.object(forKey: Self.notifiedKey) as? Int64 }
        set { defaults.set(newValue, forKey: Self.notifiedKey) }
    }
    private static let notifiedKey = "app-update-notified-build"
    private static let cacheKey = "app-update-policy-v1"
    private static let resumeKey = "app-update-resume-build"
    private static let dismissedKey = "app-update-dismissed-build"

    public init(identity: AppUpdateIdentity = .current, configuration: AppUpdateConfiguration = .load(), defaults: UserDefaults = .standard,
                engine: AppUpdateEngine? = nil, relocation: AppRelocation = .live, stallDelay: Duration = .seconds(60),
                now: @escaping () -> Date = Date.init, fetch: @escaping (AppUpdateIdentity) async throws -> AppUpdatePolicy) {
        self.identity = identity; self.configuration = configuration; self.defaults = defaults; self.fetch = fetch
        self.stallDelay = stallDelay; self.now = now
        self.engine = engine ?? SparkleUpdateEngine(); self.relocation = relocation
        state.installationConfigured = configuration.ready; state.needsRelocation = relocation.needed
        if let data = defaults.data(forKey: Self.cacheKey), let policy = try? JSONDecoder().decode(AppUpdatePolicy.self, from: data),
           policy.currentBuild == identity.build, policy.isRequired { state.policy = policy; state.visible = true; state.stage = .available }
        observer = NotificationCenter.default.publisher(for: Self.requiredNotification).sink { [weak self] notification in
            guard let data = notification.object as? Data else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.requireUpdate(from: data)
                await self.check(force: true)
            }
        }
    }
    public static func networkFetch(baseURL: URL) -> (AppUpdateIdentity) async throws -> AppUpdatePolicy {
        { identity in
            guard baseURL.scheme == "https", identity.build > 0 else { throw AppUpdateFailure.invalidResponse }
            var url = URLComponents(url: baseURL.appending(path: "/v1/app-updates/check"), resolvingAgainstBaseURL: false)!
            url.queryItems = [.init(name: "platform", value: "macos"), .init(name: "channel", value: "stable"),
                .init(name: "osVersion", value: identity.osVersion), .init(name: "architecture", value: identity.architecture),
                .init(name: "buildNumber", value: String(identity.build))]
            var request = URLRequest(url: url.url!); request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppUpdateFailure.invalidResponse }
            return try JSONDecoder().decode(AppUpdatePolicy.self, from: data)
        }
    }
    public func check(force: Bool = false) async {
        guard !isApplyingUpdate else { return }
        if let checkTask {
            let id = checkID
            if force { state.visible = true; state.stage = .checking }
            await checkTask.value
            if force, checkID == id { state.visible = true }
            return
        }
        guard force || now() >= nextCheck else { return }
        let id = UUID(); checkID = id
        let task = Task { [weak self] in
            guard let self else { return }
            if force { self.state.visible = true; self.state.stage = .checking }
            do {
                let policy = try await self.fetch(self.identity)
                guard !Task.isCancelled else { return }
                guard policy.currentBuild == self.identity.build else { throw AppUpdateFailure.invalidResponse }
                let installed = await self.findInstalledUpdate(for: policy)
                guard !Task.isCancelled, !self.isApplyingUpdate else { return }
                self.accept(policy, installed: installed)
                self.resumeAfterRelocation()
                if force { self.state.visible = true }
                self.failures = 0; self.nextCheck = self.now().addingTimeInterval(900); self.lastSuccess = self.now()
                if !force { await self.announceIfNew(policy) }
            } catch {
                guard !Task.isCancelled, !self.isApplyingUpdate else { return }
                self.failures += 1; self.nextCheck = self.now().addingTimeInterval(min(300, pow(2, Double(min(self.failures, 8)))))
                self.state.stage = .failed; self.state.error = L10n.t("업데이트를 확인하지 못했어요. 연결을 확인하고 다시 시도해 주세요.")
                self.state.visible = force || self.state.policy?.isRequired == true
            }
        }
        checkTask = task
        await task.value
        if checkID == id { checkTask = nil }
    }
    /// The running app's periodic check: only once `staleInterval` has passed since the last successful check.
    public func checkIfStale() async {
        guard now() >= (lastSuccess ?? .distantPast).addingTimeInterval(Self.staleInterval) else { return }
        await check()
    }
    /// The update notice an automatic feed read just raised also goes out as a macOS notice, once per build.
    private func announceIfNew(_ policy: AppUpdatePolicy) async {
        guard state.visible, let build = policy.targetRelease?.buildNumber, notifiedBuild != build, let announce else { return }
        if panelVisible { notifiedBuild = build; return }
        if await announce(policy) { notifiedBuild = build }
    }
    private var isApplyingUpdate: Bool {
        [.downloading, .validating, .extracting, .preparing, .installing, .relaunched].contains(state.stage)
    }
    func requireUpdate(from data: Data) {
        let decoded = try? JSONDecoder().decode(AppUpdatePolicy.self, from: data)
        accept(decoded?.isRequired == true ? decoded! : AppUpdatePolicy(decision: .required, currentBuild: identity.build,
            minimumSupportedBuild: 0, policyVersion: 0, targetRelease: nil, reason: L10n.t("서버에서 업데이트를 요청했어요. 배포 정보를 다시 확인해 주세요.")))
    }
    private func accept(_ policy: AppUpdatePolicy, installed: AppRelocation.InstalledApp? = nil) {
        if let previous = state.policy, previous.isRequired && previous.policyVersion > policy.policyVersion { return }
        installedApp = installed
        state.installedVersion = installed?.version
        state.policy = policy; state.stage = .available; state.error = nil
        state.relocationFailure = nil
        state.visible = policy.isRequired || (policy.targetRelease != nil && dismissedBuild != policy.targetRelease?.buildNumber)
        if let data = try? JSONEncoder().encode(policy) { defaults.set(data, forKey: Self.cacheKey) }
    }

    private func findInstalledUpdate(for policy: AppUpdatePolicy) async -> AppRelocation.InstalledApp? {
        guard relocation.needed, let release = policy.targetRelease else { return nil }
        let minimumBuild = max(release.buildNumber, policy.minimumSupportedBuild)
        let find = relocation.findInstalled
        return await Task.detached { find(minimumBuild) }.value
    }

    public func openInstalledApp() {
        guard state.canOpenInstalled, let installedApp else { return }
        state.stage = .preparing; state.error = nil; state.visible = true
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let prepare = self.prepareForInstallation else { throw AppUpdateFailure.localSaveFailed }
                try await prepare()
            } catch {
                self.failed(AppUpdateFailure.localSaveFailed.localizedDescription)
                return
            }
            self.defaults.removeObject(forKey: Self.resumeKey)
            let open = self.relocation.openInstalled
            do {
                try await Task.detached { try open(installedApp) }.value
                self.state.stage = .relaunched
                self.relocation.quit()
            } catch {
                self.failed(L10n.t("설치된 앱을 열지 못했어요. 설치 상태를 확인하고 다시 시도해 주세요."))
            }
        }
    }
    public func install() {
        guard state.canInstall, let release = state.policy?.targetRelease else { return }
        if state.needsRelocation { relocate(); return }
        do {
            try configuration.validate(release, identity: identity)
            state.stage = .checking; state.error = nil; state.received = 0; state.total = nil; state.visible = true
            try engine.start(release: release, callbacks: AppUpdateCallbacks(
                progress: { [weak self] received, total in
                    guard let self else { return }
                    if self.state.stage != .downloading { self.enter(.downloading) }
                    self.state.received = received; self.state.total = total
                },
                stage: { [weak self] stage in self?.enter(stage) },
                prepare: { [weak self] in
                    guard let self, let prepare = self.prepareForInstallation else { throw AppUpdateFailure.localSaveFailed }
                    self.state.stage = .preparing; try await prepare(); self.state.stage = .installing
                }, failed: { [weak self] message in self?.failed(message) }))
        } catch { failed(updateFailureText(error)) }
    }
    /// The moved copy finishes the update its read-only original was asked for. One attempt, then the flag is gone.
    private func resumeAfterRelocation() {
        guard let build = defaults.object(forKey: Self.resumeKey) as? Int64 else { return }
        defaults.removeObject(forKey: Self.resumeKey)
        guard !state.needsRelocation, state.canInstall, state.policy?.targetRelease?.buildNumber == build else { return }
        resumingInstallation?()
        install()
    }
    /// Sparkle cannot replace a bundle on a read-only volume, so the app first copies itself to Applications
    /// and the copy continues the update.
    private func relocate() {
        state.stage = .preparing; state.error = nil; state.relocationFailure = nil; state.visible = true
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let prepare = self.prepareForInstallation else { throw AppUpdateFailure.localSaveFailed }
                try await prepare()
                self.defaults.set(self.state.policy?.targetRelease?.buildNumber, forKey: Self.resumeKey)
                let perform = self.relocation.perform
                try await Task.detached { try perform() }.value
                self.state.stage = .relaunched
                self.relocation.quit()
            } catch {
                self.defaults.removeObject(forKey: Self.resumeKey)
                let reason = error as? AppRelocationFailure
                if reason == .existingNewer, let policy = self.state.policy,
                   let installed = await self.findInstalledUpdate(for: policy) {
                    self.accept(policy, installed: installed)
                    self.state.visible = true
                    self.installationFailed?()
                    return
                }
                self.state.relocationFailure = reason?.rawValue ?? "save"
                self.failed(reason == .existingNewer ? L10n.t("응용 프로그램 폴더에 다른 PokeAIlday가 이미 있어요. 그 앱을 실행해 주세요.")
                    : reason == nil ? updateFailureText(error)
                    : L10n.t("앱을 옮기지 못했어요. Finder에서 PokeAIlday를 응용 프로그램 폴더로 끌어 옮겨 주세요."))
            }
        }
    }
    /// A download, check or unpack that is still the current stage after `stallDelay` is marked stalled.
    private func enter(_ stage: AppUpdateDisplayState.Stage) {
        state.stage = stage; state.stalled = false; stallID = UUID()
        guard [.downloading, .validating, .extracting].contains(stage) else { return }
        let id = stallID, delay = stallDelay
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, self.stallID == id, self.state.stage == stage else { return }
            self.state.stalled = true
        }
    }
    private func failed(_ message: String) {
        state.stage = .failed; state.error = message; state.visible = true; installationFailed?()
    }
    public func cancel() {
        guard state.canCancel else { return }
        checkTask?.cancel(); checkTask = nil; checkID = UUID()
        stallID = UUID(); engine.cancel(); state.stage = .available; state.stalled = false; state.received = 0; state.total = nil
    }
    public func dismiss() {
        guard state.canDismiss else { return }
        if state.canCancel { cancel() }
        else if state.stalled {
            stallID = UUID(); engine.cancel()
            state.stage = .available; state.stalled = false; state.received = 0; state.total = nil
        }
        dismissedBuild = state.policy?.targetRelease?.buildNumber; state.visible = false
    }
}
