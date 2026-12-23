import AppUpdates
import AppKit
import Combine
import DesktopPetWindow
import GitHubProfilePet
import PetDomain
import PetPresentation
import SwiftUI
import CoreText

@main
enum PokeAIldayLauncher {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().elementsEqual(["--verify-battle-catalogs"]) {
            do { try verifyBundledBattleCatalogs() }
            catch {
                FileHandle.standardError.write(Data("Battle catalog check failed: \(error as NSError)\n".utf8))
                exit(EXIT_FAILURE)
            }
            print("Battle catalogs verified")
            return
        }
        PokeAIldayApp.main()
    }
}

struct PokeAIldayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let bundleID = Bundle.main.bundleIdentifier ?? "com.pokeailday.macos"
    private static let existingPetNotification = Notification.Name("\(bundleID).showExistingPet")
    private var instanceLock: SingleInstanceLock?
    private var petPanel: FloatingPetPanel?
    private var menuBarItem: PetMenuBarItem?
    private var petSizeSubscription: AnyCancellable?
    private var quitShortcutMonitor: Any?
    private var waitingToQuit = false
    private lazy var spriteLoader = PokemonSpriteLoader()
    private var firstLaunchAnalyticsID: UUID?
    private lazy var tokenUsageStore = TokenUsageStore(
        analytics: MixpanelAnalyticsRecorder.make(linkedQAID: firstLaunchAnalyticsID),
        firstLaunchAnalyticsID: firstLaunchAnalyticsID,
        isQARun: MixpanelAnalyticsRecorder.isQARun
    )
    private lazy var updates = AppUpdateCoordinator(fetch: Self.updateFetch())
    private var updateAnalytics = AppUpdateAnalytics(canReplace: !AppRelocator.isOnReadOnlyVolume(Bundle.main.bundleURL))
    private var updateAnalyticsSubscription: AnyCancellable?
    private var staleUpdateTimer: Timer?
    private var loginItemSubscription: AnyCancellable?
    private var githubPet: GitHubPetCoordinator?
    private var githubPetSubscription: AnyCancellable?
    private var crashDiagnostics: CrashDiagnosticSubscriber?

    /// The GitHub profile pet follows the first party slot (spec 2026-12-21-github-readme-pet-gif).
    private func startGitHubPet() {
        let clientID = Bundle.main.object(forInfoDictionaryKey: "PokeAIldayGitHubClientID") as? String ?? ""
        let gif = ProfilePetGIF(menuIcon: { [spriteLoader] in spriteLoader.menuIcon(for: $0) }, assetBundle: .main)
        let coordinator = GitHubPetCoordinator(clientID: clientID, record: { [weak tokenUsageStore] in
            tokenUsageStore?.recordAppEvent($0)
        }) { try await gif.render($0, language: $1, look: $2) }
        tokenUsageStore.githubPet = coordinator
        githubPet = coordinator
        coordinator.start()
        githubPetSubscription = tokenUsageStore.gameChanges.sink { [weak coordinator] in coordinator?.gameChanged($0) }
    }

    private static func updateFetch() -> (AppUpdateIdentity) async throws -> AppUpdatePolicy {
        #if DEBUG
        // A Debug build runs beside the installed app under its own bundle ID; an update would replace it with a release.
        return { AppUpdatePolicy(decision: .upToDate, currentBuild: $0.build, minimumSupportedBuild: 0, policyVersion: 0, targetRelease: nil) }
        #else
        if let feed = (Bundle.main.object(forInfoDictionaryKey: "PokeAIldayReleaseFeedURL") as? String).flatMap(URL.init(string:)),
           feed.scheme == "https" {
            return AppUpdateCoordinator.staticFeedFetch(url: feed, fallbackHost: AppUpdateConfiguration.load().fallbackHost)
        }
        return AppUpdateCoordinator.networkFetch(
            baseURL: URL(string: Bundle.main.object(forInfoDictionaryKey: "PokeAIldayAPIBaseURL") as? String ?? "https://api.pokeailday.example")!)
        #endif
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard instanceLock == nil, firstLaunchAnalyticsID == nil else {
            showExistingPet()
            return
        }
        let trafficType = MixpanelAnalyticsRecorder.isQARun ? "qa" : "production"
        firstLaunchAnalyticsID = urls.lazy.compactMap { url -> UUID? in
            guard let route = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  route.scheme == "pokeailday", route.host == "onboarding", route.path.isEmpty,
                  route.user == nil, route.password == nil, route.port == nil, route.fragment == nil,
                  let items = route.queryItems, items.count == 2,
                  items.first(where: { $0.name == "traffic_type" })?.value == trafficType,
                  let value = items.first(where: { $0.name == "id" })?.value else { return nil }
            return UUID(uuidString: value)
        }.first
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A second instance or the disk-image installer may exit without ever opening a local profile.
        guard petPanel != nil else { return .terminateNow }
        if !waitingToQuit {
            waitingToQuit = true
            let reason = tokenUsageStore.quitReason ?? (updates.isApplyingUpdate ? "update" : "other")
            tokenUsageStore.recordAppEvent(AnalyticsEvent(name: "app_quit", properties: ["quitReason": .string(reason)]))
            Task {
                while tokenUsageStore.hasPendingLocalSave { try? await Task.sleep(for: .milliseconds(20)) }
                await tokenUsageStore.flushAnalytics(timeout: .seconds(1))
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.language = LanguagePreference.stored().resolved()
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true)
            instanceLock = try SingleInstanceLock(at: support.appendingPathComponent("\(Self.bundleID)/instance.lock"))
            guard instanceLock != nil else {
                DistributedNotificationCenter.default().postNotificationName(Self.existingPetNotification,
                    object: nil, userInfo: nil, deliverImmediately: true)
                NSApp.terminate(nil)
                return
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = L10n.t("앱 실행 상태를 확인할 수 없습니다.")
            alert.informativeText = L10n.t("중복 실행을 방지하기 위해 종료합니다. Application Support 폴더의 접근 권한을 확인해 주세요.")
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        if AppRelocator.isOnReadOnlyVolume(Bundle.main.bundleURL),
           !CommandLine.arguments.contains(AppRelocator.firstInstallLaunchArgument) {
            presentDiskImageInstallation()
            return
        }
        AppRelocator.ejectInstallDiskImages()
        PetDisplayPreferences.resetPanelForLaunch()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showExistingPet),
            name: Self.existingPetNotification, object: nil)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        NSApp.setActivationPolicy(.accessory)
        // An accessory app has no menu bar, so ⌘Q is handled here. Local monitors only see keys sent to this app's
        // windows (the game panel or a clicked pet), never another app's.
        quitShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard AppQuitShortcut.matches(event) else { return event }
            MainActor.assumeIsolated { self.tokenUsageStore.quitReason = "shortcut" }
            NSApp.terminate(nil)
            return nil
        }

        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenLockChanged(_:)),
                name: Notification.Name(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemWillPowerOff(_:)),
            name: NSWorkspace.willPowerOffNotification, object: nil)
        tokenUsageStore.start()
        // The static feed only offers optional updates, so the local profile shares the same update flow.
        tokenUsageStore.setAppUpdateBlocked(updates.state.blocksGameplay)
        updates.prepareForInstallation = { [weak tokenUsageStore] in
            guard let tokenUsageStore else { throw AppUpdateFailure.localSaveFailed }
            try await tokenUsageStore.prepareForAppUpdate()
        }
        updates.installationFailed = { [weak tokenUsageStore] in tokenUsageStore?.resumeAfterFailedAppUpdate() }
        updates.resumingInstallation = { [weak self] in self?.recordUpdateStarted() }
        [AppUpdateAnalytics.launchEvent(defaults: .standard, build: AppUpdateIdentity.current.build),
         AppUpdateAnalytics.moveLaunchEvent(defaults: .standard, canReplace: updateAnalytics.canReplace)]
            .compactMap { $0 }.forEach(tokenUsageStore.recordAppEvent)
        crashDiagnostics = CrashDiagnosticSubscriber { [weak tokenUsageStore] in tokenUsageStore?.recordAppEvent($0) }
        updateAnalyticsSubscription = updates.$state.sink { [weak self] state in
            guard let self else { return }
            self.updateAnalytics.events(for: state).forEach(self.tokenUsageStore.recordAppEvent)
        }
        updates.announce = { [weak tokenUsageStore] policy in await tokenUsageStore?.announceAppUpdate(policy) ?? false }
        tokenUsageStore.onOpenAppUpdate = { [weak self] in
            NotificationCenter.default.post(name: PetMenuCommand.openPanelNotification, object: nil)
            Task { await self?.updates.check(force: true) }
        }
        Task { await updates.check() }
        // A timer does not fire during sleep; after waking, the next tick checks if the last check is stale.
        staleUpdateTimer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.updates.checkIfStale() }
        }
        startGitHubPet()
        loginItemSubscription = tokenUsageStore.gameChanges.map { !$0.pokemon.isEmpty }.removeDuplicates().sink { [weak self] hasStarter in
            guard let self, let event = LoginItem.registerOnce(hasStarter: hasStarter, eligible: Self.canRegisterLoginItem,
                defaults: .standard, register: LoginItem.registerMainApp) else { return }
            self.tokenUsageStore.recordAppEvent(event)
        }

        let walkingDirection = CurrentValueSubject<Bool?, Never>(nil)
        let jumps = CurrentValueSubject<PetJump?, Never>(nil)
        let panel = FloatingPetPanel { panel in
            UpdateAwarePetView(store: tokenUsageStore, updates: updates,
                onInstall: { [weak self] in
                    self?.recordUpdateStarted()
                    self?.updates.install()
                },
                sprite: spriteLoader.image, metrics: spriteLoader.metrics, menuIcon: spriteLoader.menuIcon,
                walkingDirection: walkingDirection, jumps: jumps,
                onTopContentInsetChange: { [weak panel] in panel?.topContentInset = $0 },
                onBottomContentInsetChange: { [weak panel] in panel?.bottomContentInset = $0 },
                onWalkingEnabledChange: { [weak panel] in panel?.allowsWalking = $0 },
                onRoamingActivityChange: { [weak panel] in panel?.isRoamingActive = $0 },
                onWalkingBoundsChange: { [weak panel] in panel?.walkingBounds = $0 })
        }
        panel.onWalkingDirectionChange = { walkingDirection.send($0) }
        panel.onJump = { jumps.send(PetJump(start: Date(), crouch: FloatingPetPanel.jumpCrouch, air: $0)) }
        let preferenceChanges = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in () }
            .prepend(())
        var shownSize: CGSize?
        petSizeSubscription = tokenUsageStore.gameChanges
            .map { $0.active != nil }
            .removeDuplicates()
            .combineLatest(preferenceChanges)
            .map { hasPokemon, _ in
                PetSurfaceMetrics.size(hasPokemon: hasPokemon, scale: PetDisplayPreferences.petScale(),
                    mini: UserDefaults.standard.bool(forKey: PetDisplayPreferences.miniPetKey))
            }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak panel] size in
                guard let panel else { return }
                // Grow and shrink around the pet's center, keeping it fully on screen. The SwiftUI host may already
                // have resized the window from its top-left corner, so the old center comes from that corner and
                // the previous size rather than from the current frame.
                let old = shownSize ?? panel.frame.size
                shownSize = size
                let current = CGRect(x: panel.frame.minX, y: panel.frame.maxY - old.height, width: old.width, height: old.height)
                guard let screen = panel.petScreen else { return panel.setContentSize(size) }
                panel.setFrame(PetDisplayPreferences.petFrame(current: current, size: size, visibleFrame: panel.positioningArea(on: screen)),
                               display: true)
            }
        petPanel = panel
        menuBarItem = PetMenuBarItem { [weak tokenUsageStore] in tokenUsageStore?.game.active != nil }
        if let origin = CloudTransport.configuredOrigin {
            let account = CloudAccount(store: tokenUsageStore, api: CloudTransport(origin: origin, defaults: tokenUsageStore.defaults))
            menuBarItem?.openCloud = { account.show() }
            account.start()
        }
        panel.allowsWalking = UserDefaults.standard.bool(forKey: PetDisplayPreferences.walkingKey)
        panel.isRoamingActive = tokenUsageStore.isAgentActive
        panel.orderFrontRegardless()
    }

    private func presentDiskImageInstallation() {
        let installed = AppRelocator.installedAppForFirstLaunch() != nil
        let alert = NSAlert()
        alert.messageText = L10n.t("응용 프로그램에서 PokeAIlday를 열어 주세요")
        alert.informativeText = installed
            ? L10n.t("이 Mac에 설치된 PokeAIlday가 있어요.")
            : L10n.t("PokeAIlday를 응용 프로그램 폴더에 복사한 뒤 열 수 있어요.")
        alert.addButton(withTitle: installed ? L10n.t("설치된 앱 열기") : L10n.t("응용 프로그램으로 옮기고 열기"))
        alert.addButton(withTitle: L10n.t("Finder로 돌아가기")).keyEquivalent = "\u{1b}"
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            do {
                try AppRelocator.openFromApplicationsAfterFirstLaunch()
            } catch {
                let failure = NSAlert()
                failure.messageText = L10n.t("PokeAIlday 설치를 마치지 못했어요")
                failure.informativeText = L10n.t("Finder에서 PokeAIlday를 응용 프로그램 폴더로 끌어 옮긴 뒤 열어 주세요. 이미 설치되어 있다면 그 앱을 열어 주세요.")
                failure.addButton(withTitle: L10n.t("Finder로 돌아가기"))
                failure.runModal()
            }
        }
        NSApp.terminate(nil)
    }

    @objc private func showExistingPet() {
        petPanel?.orderFrontRegardless()
        NSApp.activate()
    }

    /// Debug builds and copies on a read-only volume (a mounted DMG) would register a path that later disappears;
    /// the copy that updating moves to Applications registers instead.
    private static var canRegisterLoginItem: Bool {
        #if DEBUG
        false
        #else
        !AppRelocator.isOnReadOnlyVolume(Bundle.main.bundleURL)
        #endif
    }

    private func recordUpdateStarted() {
        if let event = updateAnalytics.started(updates.state, defaults: .standard) { tokenUsageStore.recordAppEvent(event) }
    }

    /// Shutdown, restart and log out all post this before the app is asked to quit.
    @objc private func systemWillPowerOff(_ notification: Notification) { tokenUsageStore.quitReason = "systemShutdown" }

    @objc private func screenLockChanged(_ notification: Notification) {
        // Never resume discovery on the strength of a distributed notification alone.
        tokenUsageStore.setNearbyVisible(notification.name.rawValue == "com.apple.screenIsUnlocked" &&
                                         TokenUsageStore.canAdvertiseNearby())
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showExistingPet()
        return true
    }
}

@MainActor
private struct UpdateAwarePetView: View {
    let store: TokenUsageStore
    @ObservedObject var updates: AppUpdateCoordinator
    let onInstall: () -> Void
    let sprite: (String) -> NSImage?
    let metrics: (String) -> SpriteDisplayMetrics?
    let menuIcon: (String) -> NSImage?
    let walkingDirection: CurrentValueSubject<Bool?, Never>
    let jumps: CurrentValueSubject<PetJump?, Never>
    @State private var walkingRight: Bool? = nil
    @State private var jump: PetJump? = nil
    let onTopContentInsetChange: (CGFloat) -> Void
    let onBottomContentInsetChange: (CGFloat) -> Void
    let onWalkingEnabledChange: (Bool) -> Void
    let onRoamingActivityChange: (Bool) -> Void
    let onWalkingBoundsChange: (CGRect?) -> Void
    var body: some View {
        PetView(tokenUsageStore: store, sprite: sprite, spriteMetrics: metrics, menuIcon: menuIcon, walkingRight: walkingRight, jump: jump,
                updateState: updates.state, onCheckUpdates: { force in Task { await updates.check(force: force) } },
                onInstallUpdate: onInstall, onOpenInstalledApp: updates.openInstalledApp,
                onDismissUpdate: updates.dismiss, onCancelUpdate: updates.cancel,
                onPanelVisibilityChange: { updates.panelVisible = $0 },
                onTopContentInsetChange: onTopContentInsetChange, onBottomContentInsetChange: onBottomContentInsetChange,
                onWalkingEnabledChange: onWalkingEnabledChange,
                onRoamingActivityChange: onRoamingActivityChange, onWalkingBoundsChange: onWalkingBoundsChange)
            .onReceive(updates.$state) { store.setAppUpdateBlocked($0.blocksGameplay) }
            .onReceive(walkingDirection) { walkingRight = $0 }
            .onReceive(jumps) { jump = $0 }
            .task(id: jump) {
                guard let current = jump else { return }
                let remaining = current.end.timeIntervalSinceNow
                if remaining > 0 {
                    do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                }
                if jump == current { jump = nil }
            }
    }
}
