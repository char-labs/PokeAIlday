import AppKit
import GitHubProfilePet
import Network
import Observation
import PetDomain
import PetPresentation

/// What the coordinator needs from `GitHubPetPublisher`; a recording fake in tests.
protocol GitHubPetPublishing: Sendable {
    func publish(gif: Data, language: AppLanguage, mode: PublishMode) async -> PublishOutcome
    func remove() async -> PublishOutcome
    var readmeShowsPet: Bool? { get async }
}

extension GitHubPetPublisher: GitHubPetPublishing {}

/// The GitHub tokens as JSON in the app's Keychain item.
struct KeychainGitHubTokenStore: GitHubTokenStore {
    static let key = "github-profile-pet-tokens"

    func load() -> GitHubTokens? {
        Keychain.read(key: Self.key).flatMap { try? JSONDecoder().decode(GitHubTokens.self, from: Data($0.utf8)) }
    }

    func save(_ tokens: GitHubTokens) throws {
        try Keychain.write(String(decoding: try JSONEncoder().encode(tokens), as: UTF8.self), key: Self.key)
    }

    func delete() { Keychain.delete(key: Self.key) }
}

/// The tokens as JSON in a file only the user can read. Debug builds use it instead of the Keychain: each Debug
/// build is signed anew, so the Keychain asked for the login password after every build (2026-12-22 user request).
struct FileGitHubTokenStore: GitHubTokenStore {
    let url: URL

    /// `~/Library/Application Support/<bundle ID>/github-tokens.json`, under the isolated home in QA.
    static func appSupport() -> FileGitHubTokenStore {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return FileGitHubTokenStore(url: support.appendingPathComponent("\(Bundle.main.bundleIdentifier ?? "com.pokeailday.macos")/github-tokens.json"))
    }

    func load() -> GitHubTokens? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(GitHubTokens.self, from: $0) }
    }

    func save(_ tokens: GitHubTokens) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(tokens).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func delete() { try? FileManager.default.removeItem(at: url) }
}

/// Keeps the tokens in memory after the first Keychain read. Every Keychain read of an app whose signature changed
/// since the item was saved (each Debug build, each update of the ad-hoc signed app) asks for the login password,
/// so the publisher must not read it on every publish (2026-12-22 user report).
final class CachedGitHubTokenStore: GitHubTokenStore, @unchecked Sendable {
    private let store: any GitHubTokenStore
    private let lock = NSLock()
    /// nil until read; a failed read (password refused) is not kept, so the next publish asks again.
    private var cached: GitHubTokens??

    init(_ store: any GitHubTokenStore) { self.store = store }

    func load() -> GitHubTokens? {
        lock.withLock {
            if let cached { return cached }
            let tokens = store.load()
            if tokens != nil { cached = .some(tokens) }
            return tokens
        }
    }

    func save(_ tokens: GitHubTokens) throws {
        try lock.withLock {
            try store.save(tokens)
            cached = .some(tokens)
        }
    }

    func delete() {
        lock.withLock {
            store.delete()
            cached = .some(nil)
        }
    }
}

/// Keeps the GitHub profile pet in step with the party's lead (spec 2026-12-21-github-readme-pet-gif §2–5):
/// one device login, then every change of what the GIF shows is published after a quiet minute, with no server.
@MainActor @Observable
final class GitHubPetCoordinator: GitHubPetViewState {
    nonisolated static let loginKey = "github-pet-login"
    nonisolated static let publishedKey = "github-pet-published"
    static let lastPublishedKey = "github-pet-last-published"
    static let lastFailureKey = "github-pet-last-failure"
    nonisolated static let autoPublishKey = "github-pet-auto-publish"
    static let miniKey = "github-pet-mini"
    static let scaleKey = "github-pet-scale"
    /// Set while another Mac publishes the pet; 자동 반영 is off meanwhile.
    static let takenOverKey = "github-pet-taken-over"
    static let ownerKey = "github-pet-mac-id"
    /// Set while the README has no pet: taken off in the app, or found deleted on GitHub.
    nonisolated static let offReadmeKey = "github-pet-off-readme"
    static let appSlug = "pokeailday"

    let githubAvailable: Bool
    private(set) var githubStatus: GitHubPetStatus = .disconnected
    private(set) var githubMessage: String?
    private(set) var githubMini: Bool
    /// The GIF's size, 1× or 2× (spec §1.8); kept on this Mac.
    private(set) var githubPetScale: Int
    private(set) var githubUninstallLogin: String?
    private(set) var githubStandIn: GamePokemon?

    @ObservationIgnored private let client: GitHubClient?
    @ObservationIgnored private let publisher: (any GitHubPetPublishing)?
    @ObservationIgnored private let tokens: GitHubTokenStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let quietPeriod: Duration
    @ObservationIgnored private let appVersion: String
    @ObservationIgnored private let setupCheckInterval: Duration
    @ObservationIgnored private let openURL: @MainActor (URL) -> Void
    /// Draws the GIF: the pet, the language of its name, and whether it is the mini pet.
    @ObservationIgnored private let render: @MainActor (GamePokemon, AppLanguage, ProfilePetLook) async throws -> Data
    /// Product analytics (spec 2026-12-23-github-pet-analytics); never the login, the repo or an error's text.
    @ObservationIgnored private let record: @MainActor (AnalyticsEvent) -> Void
    @ObservationIgnored private var pet: GamePokemon?
    @ObservationIgnored private var online = true
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var login: Task<Void, Never>?
    /// Checks for the profile repo and the app installation while the user makes them in the browser.
    @ObservationIgnored private var setupWait: Task<Void, Never>?
    /// The last GIF drawn, so the setup checks do not draw the same one again.
    @ObservationIgnored private var rendered: (shown: Shown, gif: Data)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    /// What the GIF shows besides the pet; `displaySwitchesChanged` follows the desktop switches.
    @ObservationIgnored private var shownLook = ProfilePetLook()

    /// This Mac's random ID, made once: it names nobody, only tells the last connected Mac apart in the README block.
    static func owner(in defaults: UserDefaults) -> String {
        if let id = defaults.string(forKey: ownerKey) { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: ownerKey)
        return id
    }

    /// Release builds keep the tokens in the Keychain; Debug builds in a file (see `FileGitHubTokenStore`).
    nonisolated static func defaultTokenStore() -> any GitHubTokenStore {
        #if DEBUG
        FileGitHubTokenStore.appSupport()
        #else
        CachedGitHubTokenStore(KeychainGitHubTokenStore())
        #endif
    }

    /// `publisher` overrides the real one built from `clientID` (tests); an empty `clientID` turns the feature off.
    init(clientID: String, publisher: (any GitHubPetPublishing)? = nil, tokens: GitHubTokenStore = GitHubPetCoordinator.defaultTokenStore(),
         defaults: UserDefaults = .standard, quietPeriod: Duration = PublicPet.quietPeriod,
         appVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
         setupCheckInterval: Duration = .seconds(5), openURL: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) },
         record: @escaping @MainActor (AnalyticsEvent) -> Void = { _ in },
         render: @escaping @MainActor (GamePokemon, AppLanguage, ProfilePetLook) async throws -> Data) {
        let available = !clientID.isEmpty
        let client = available ? GitHubClient(clientID: clientID, transport: URLSession.shared) : nil
        githubAvailable = available
        self.client = client
        self.publisher = available ? publisher ?? client.map { GitHubPetPublisher(client: $0, tokens: tokens, owner: Self.owner(in: defaults)) } : nil
        self.tokens = tokens
        self.defaults = defaults
        self.quietPeriod = quietPeriod
        self.appVersion = appVersion
        self.setupCheckInterval = setupCheckInterval
        self.openURL = openURL
        self.record = record
        self.render = render
        githubMini = defaults.bool(forKey: Self.miniKey)
        githubPetScale = defaults.object(forKey: Self.scaleKey) as? Int ?? ProfilePetGIF.defaultScale
        shownLook = Self.look(mini: githubMini, scale: githubPetScale, in: defaults)
        published = defaults.data(forKey: Self.publishedKey).flatMap { try? JSONDecoder().decode(Shown.self, from: $0) }
        if available, tokens.load() != nil, defaults.string(forKey: Self.loginKey) != nil { githubStatus = connectedStatus() }
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaySwitchesChanged() }
        })
    }

    /// Re-checks the repo when the user comes back from the browser, and publishes what changed while offline.
    func start() {
        guard githubAvailable else { return }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.returnedFromBrowser() }
        })
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.setOnline(online) }
        }
        monitor.start(queue: .global(qos: .utility))
        pathMonitor = monitor
    }

    func gameChanged(_ game: TrainerGame) {
        let lead = game.lead
        let standIn = game.pokemon.first.flatMap { $0.hp == 0 && $0.id != lead?.id ? lead : nil }
        // Game changes come with every token tick; redraw the screen only for another Pokémon.
        if standIn?.id != githubStandIn?.id || standIn?.name != githubStandIn?.name { githubStandIn = standIn }
        petChanged(lead)
    }

    func petChanged(_ pet: GamePokemon?) {
        self.pet = pet
        scheduleAutomaticPublish()
    }

    func setOnline(_ online: Bool) {
        if online, !self.online { failed = nil }
        self.online = online
        if online { scheduleAutomaticPublish() }
    }

    // MARK: GitHubPetViewState

    func connectGitHub() {
        guard let client else { return }
        login?.cancel()
        githubMessage = nil
        githubUninstallLogin = nil
        githubStatus = .working
        record(AnalyticsEvent(name: "github_pet_connect_started"))
        login = Task {
            do {
                let code = try await client.startDeviceLogin()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code.userCode, forType: .string)
                NSWorkspace.shared.open(code.verificationURL)
                githubStatus = .waitingForCode(userCode: code.userCode)
                let fresh = try await client.pollToken(code)
                try tokens.save(fresh)
                defaults.set(try await client.login(token: fresh.access), forKey: Self.loginKey)
                record(AnalyticsEvent(name: "github_pet_connected"))
                await publish(.firstOrManual)
            } catch is CancellationError {
            } catch let error as GitHubError {
                githubStatus = .disconnected
                githubMessage = switch error {
                case .expired: L10n.t("코드 시간이 지났어요. 다시 연결해 주세요.")
                case .denied: L10n.t("GitHub에서 연결을 거절했어요.")
                default: L10n.t("GitHub에 연결하지 못했어요. 인터넷 연결을 확인해 주세요.")
                }
                recordConnectFailure(error)
            } catch {
                // A cancelled request is the user's own new try or disconnect, not a failure.
                guard !Task.isCancelled else { return }
                recordConnectFailure(nil)
                githubStatus = .disconnected
                githubMessage = L10n.t("GitHub에 연결하지 못했어요. 인터넷 연결을 확인해 주세요.")
            }
        }
    }

    func recheckGitHub() { Task { await publish(.firstOrManual) } }

    func publishGitHubNow() { Task { await publish(.firstOrManual) } }

    /// Copies the device code again, in case something else was copied after the automatic copy.
    func copyGitHubCode() {
        guard case .waitingForCode(let code) = githubStatus else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        githubMessage = L10n.t("코드를 복사했어요.")
    }

    /// The desktop pet's 이름 표시 and 경험치 표시 switches also show or hide the README pet's name and level.
    private static func look(mini: Bool, scale: Int, in defaults: UserDefaults) -> ProfilePetLook {
        ProfilePetLook(mini: mini, scale: scale, showsName: defaults.object(forKey: PetDisplayPreferences.showsNameKey) as? Bool ?? true,
                       showsLevel: defaults.object(forKey: PetDisplayPreferences.showsExperienceKey) as? Bool ?? true)
    }

    /// A flipped switch republishes the same pet without or with its name or level.
    private func displaySwitchesChanged() {
        let look = Self.look(mini: githubMini, scale: githubPetScale, in: defaults)
        guard look != shownLook else { return }
        shownLook = look
        scheduleAutomaticPublish()
    }

    /// The pet changes look, so the GIF is published again even though its name and level did not change.
    func setGitHubMini(_ on: Bool) {
        defaults.set(on, forKey: Self.miniKey)
        githubMini = on
        shownLook.mini = on
        scheduleAutomaticPublish()
    }

    func setGitHubAutoPublish(_ on: Bool) {
        // Turning it on while another Mac publishes takes the profile back, or the next publish would stop again.
        if on, defaults.bool(forKey: Self.takenOverKey) { return publishGitHubNow() }
        defaults.set(on, forKey: Self.autoPublishKey)
        failed = nil
        recordAutoPublish(on, reason: "user")
        if case .connected = githubStatus { githubStatus = connectedStatus() }
        if on { scheduleAutomaticPublish() } else { cancelPending() }
    }

    /// A new size is a new picture: with auto update on it publishes after the quiet period like any other change.
    func setGitHubPetScale(_ scale: Int) {
        guard scale != githubPetScale, ProfilePetGIF.scales.contains(scale) else { return }
        githubPetScale = scale
        shownLook.scale = scale
        defaults.set(scale, forKey: Self.scaleKey)
        scheduleAutomaticPublish()
    }

    func removeFromGitHub() {
        guard let publisher else { return }
        cancelPending()
        githubStatus = .working
        Task {
            let outcome = await publisher.remove()
            // Off, or the next change would put the GIF back without its README block.
            defaults.set(false, forKey: Self.autoPublishKey)
            defaults.removeObject(forKey: Self.takenOverKey)
            published = nil
            if outcome == .published || outcome == .unchanged {
                defaults.set(true, forKey: Self.offReadmeKey)
                recordRemoval(from: "app")
            }
            recordRemovalFailure(outcome)
            apply(outcome, mode: .firstOrManual)
            if outcome == .published { githubMessage = L10n.t("제거해도 지난 커밋에는 남아요.") }
        }
    }

    func askToDisconnectGitHub() {
        guard case .connected(let login, _, _, _) = githubStatus else { return }
        githubMessage = nil
        githubStatus = .confirmingDisconnect(login: login)
    }

    func cancelGitHubDisconnect() {
        guard case .confirmingDisconnect = githubStatus else { return }
        githubStatus = connectedStatus()
    }

    /// Removing the pet first works like 「프로필에서 제거」; if that fails the account stays connected so it can retry.
    func disconnectGitHub(removingPet: Bool) {
        guard removingPet, let publisher else { return finishDisconnect(petRemoved: false) }
        cancelPending()
        githubStatus = .working
        Task {
            let outcome = await publisher.remove()
            // Unchanged: the user had already taken it off the profile.
            guard outcome == .published || outcome == .unchanged else {
                recordRemovalFailure(outcome)
                apply(outcome, mode: .firstOrManual)
                if case .connected = githubStatus { githubMessage = L10n.t("펫을 지우지 못해서 연결은 그대로 두었어요.") }
                return
            }
            recordRemoval(from: "disconnect")
            finishDisconnect(petRemoved: true)
        }
    }

    /// Forgets the login on this Mac. The GitHub App installation stays on GitHub, which only the user can remove there.
    private func finishDisconnect(petRemoved: Bool) {
        let account = defaults.string(forKey: Self.loginKey)
        login?.cancel()
        setupWait?.cancel()
        cancelPending()
        tokens.delete()
        published = nil
        for key in [Self.loginKey, Self.lastPublishedKey, Self.lastFailureKey, Self.offReadmeKey] { defaults.removeObject(forKey: key) }
        recordDisconnect("user", petRemoved: petRemoved)
        githubUninstallLogin = account
        githubStatus = .disconnected
        githubMessage = petRemoved ? L10n.t("프로필에서 펫을 지웠어요. 지난 커밋에는 남아요.")
            : L10n.t("프로필의 펫은 그대로 남아 있어요. 다시 연결해 「프로필에서 제거」로 지울 수 있어요.")
    }

    func saveProfileGIF() {
        guard let pet else { return }
        Task {
            guard let gif = try? await render(pet, L10n.language, shownLook) else {
                githubMessage = L10n.t("GIF를 만들지 못했어요.")
                return
            }
            Self.gifSavePanel().beginAboveGamePanel { [weak self] url in self?.saveGIF(gif, to: url) }
        }
    }

    static func gifSavePanel() -> NSSavePanel {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ReadmePetBlock.gifPath
        panel.allowedContentTypes = [.gif]
        return panel
    }

    private func saveGIF(_ gif: Data, to url: URL) {
        do {
            try gif.write(to: url)
            record(AnalyticsEvent(name: "github_pet_gif_saved"))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(ReadmePetBlock.image(language: L10n.language, gif: gif), forType: .string)
            githubMessage = L10n.t("GIF를 프로필 저장소에 올리고, 복사한 줄을 README에 붙여 넣어 주세요.")
        } catch {
            githubMessage = L10n.t("GIF를 저장하지 못했어요.")
        }
    }

    // MARK: Publishing

    private var autoPublish: Bool { defaults.object(forKey: Self.autoPublishKey) as? Bool ?? true }

    /// Everything the GIF shows. Stored with its look, so a switch flipped while the app was closed is noticed too.
    private struct Shown: Codable, Equatable {
        let pet: PublicPet
        let look: ProfilePetLook
        /// An update may draw the pet differently, so each version checks its GIF once (same bytes: no commit).
        let appVersion: String
        let branch: String?
    }

    private func shown(_ pet: GamePokemon, language: AppLanguage) -> Shown {
        Shown(pet: PublicPet(pet: pet, language: language), look: shownLook, appVersion: appVersion, branch: ReadmePetBlock.branch)
    }

    /// The last published state, kept in memory too because `gameChanges` fires on every token tick.
    @ObservationIgnored private var published: Shown? {
        didSet { defaults.set(published.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.publishedKey) }
    }

    private func connectedStatus() -> GitHubPetStatus {
        .connected(login: defaults.string(forKey: Self.loginKey) ?? "", lastPublished: defaults.object(forKey: Self.lastPublishedKey) as? Date,
                   lastFailure: defaults.string(forKey: Self.lastFailureKey), autoPublish: autoPublish)
    }

    /// What `pending` is about to publish.
    @ObservationIgnored private var scheduled: Shown?

    /// Retries of one picture after a failed publish; then only a change, the user, a connection that came back or a
    /// relaunch tries again (2026-12-23 user request: no endless retries).
    private static let maxRetries = 3

    /// The picture that failed to publish and how many times in a row.
    @ObservationIgnored private var failed: (shown: Shown, count: Int)?

    private func gaveUp(on shown: Shown) -> Bool { failed.map { $0.shown == shown && $0.count > Self.maxRetries } ?? false }

    private func cancelPending() {
        pending?.cancel()
        scheduled = nil
    }

    /// A change of what the GIF shows waits out the quiet period; a newer change restarts the wait, but another
    /// report of the same state (every token tick) does not.
    private func scheduleAutomaticPublish() {
        guard githubAvailable, autoPublish, online, case .connected = githubStatus, let pet else { return }
        let current = shown(pet, language: L10n.language)
        guard current != scheduled else { return }
        cancelPending()
        guard current != published, !gaveUp(on: current) else { return }
        scheduled = current
        pending = Task { [quietPeriod] in
            guard (try? await Task.sleep(for: quietPeriod)) != nil else { return }
            await self.publish(.automatic)
            if !Task.isCancelled { scheduled = nil }
        }
    }

    /// `checkingSetup`: one of the checks of `waitForSetup`, which leaves the screen alone until something changed.
    private func publish(_ mode: PublishMode, checkingSetup: Bool = false) async {
        guard let publisher, let pet else { return }
        if !checkingSetup { setupWait?.cancel() }
        let language = L10n.language
        let current = shown(pet, language: language)
        let drawn = rendered?.shown == current ? rendered?.gif : try? await render(pet, language, current.look)
        guard let gif = drawn else { return }
        rendered = (current, gif)
        if mode == .firstOrManual, !checkingSetup { githubStatus = .working }
        let outcome = await publisher.publish(gif: gif, language: language, mode: mode)
        if checkingSetup {
            // Disconnected or checked by hand meanwhile; or a network error, which the next check may not meet.
            guard !Task.isCancelled, isWaitingForSetup else { return }
            if case .failed = outcome { return }
        }
        if mode == .firstOrManual { failed = nil }
        if case .failed = outcome { failed = (current, failed?.shown == current ? failed!.count + 1 : 1) }
        if outcome == .published || outcome == .unchanged {
            failed = nil
            let wasOff = published == nil || defaults.bool(forKey: Self.offReadmeKey)
            published = current
            let shows = await publisher.readmeShowsPet ?? true
            if shows { defaults.removeObject(forKey: Self.offReadmeKey) } else { defaults.set(true, forKey: Self.offReadmeKey) }
            if !shows, !wasOff { recordRemoval(from: "readme") }
            // An unchanged GIF counts when it brings the pet back, as after a reconnect.
            if shows, outcome == .published || wasOff {
                record(AnalyticsEvent(name: "github_pet_published", properties: [
                    "trigger": .string(Self.trigger(mode)), "newlyShown": .bool(wasOff),
                    "readmeMini": .bool(current.look.mini), "readmeScale": .int(current.look.scale)]))
            }
            // This Mac owns the profile pet again, so it follows the pet again.
            if mode == .firstOrManual, defaults.bool(forKey: Self.takenOverKey) {
                defaults.removeObject(forKey: Self.takenOverKey)
                defaults.set(true, forKey: Self.autoPublishKey)
            }
        }
        let retrying = autoPublish && !gaveUp(on: current)
        if case .failed(let error) = outcome, !retrying, !Task.isCancelled { recordPublishFailure(error, trigger: Self.trigger(mode)) }
        apply(outcome, mode: mode, retrying: retrying)
        if case .failed = outcome, !Task.isCancelled {
            if mode == .automatic { scheduled = nil }
            scheduleAutomaticPublish()
        }
        if !checkingSetup, mode == .firstOrManual { waitForSetup() }
    }

    private var isWaitingForSetup: Bool {
        switch githubStatus {
        case .needsProfileRepo, .needsInstall: true
        default: false
        }
    }

    /// Clicking the game panel does not activate the app (`.nonactivatingPanel`), so coming back from the browser is
    /// often not noticed. The app looks by itself for 10 minutes; after that 「다시 확인」 or an activation starts it again.
    private func waitForSetup(checkNow: Bool = false) {
        guard isWaitingForSetup else { return }
        setupWait?.cancel()
        setupWait = Task { [setupCheckInterval] in
            if checkNow { await publish(.firstOrManual, checkingSetup: true) }
            for _ in 0..<120 {
                guard (try? await Task.sleep(for: setupCheckInterval)) != nil, isWaitingForSetup else { return }
                await publish(.firstOrManual, checkingSetup: true)
            }
        }
    }

    /// `retrying`: a failure will be tried again by itself.
    private func apply(_ outcome: PublishOutcome, mode: PublishMode, retrying: Bool = false) {
        let previous = githubStatus
        switch outcome {
        case .published, .unchanged:
            if outcome == .published { defaults.set(Date(), forKey: Self.lastPublishedKey) }
            defaults.removeObject(forKey: Self.lastFailureKey)
            // GitHub serves the old picture for up to 5 minutes (max-age=300, whatever the URL's query says).
            if mode == .firstOrManual { githubMessage = outcome == .published ? L10n.t("새 그림은 최대 10분 뒤에 프로필에 보여요.") : nil }
            githubStatus = connectedStatus()
        case .takenOver:
            defaults.set(true, forKey: Self.takenOverKey)
            defaults.set(false, forKey: Self.autoPublishKey)
            defaults.set(L10n.t("다른 Mac에서 연결해서 자동 반영을 껐어요."), forKey: Self.lastFailureKey)
            recordAutoPublish(false, reason: "anotherMac")
            githubMessage = nil
            githubStatus = connectedStatus()
        case .needsReconnect:
            defaults.removeObject(forKey: Self.loginKey)
            recordDisconnect("expired", petRemoved: false)
            githubStatus = .disconnected
            githubMessage = L10n.t("GitHub 연결이 끊겼어요. 다시 연결해 주세요.")
        case .needsProfileRepo(let login):
            githubStatus = .needsProfileRepo(login: login)
            if previous != githubStatus { recordSetupNeed("profileRepo", mode: mode) }
            if mode == .firstOrManual, previous != githubStatus {
                open("https://github.com/new?name=\(login)&visibility=public")
            }
        case .needsInstall(let login):
            githubStatus = .needsInstall(login: login)
            if previous != githubStatus { recordSetupNeed("install", mode: mode) }
            if mode == .firstOrManual, previous != githubStatus { open("https://github.com/apps/\(Self.appSlug)/installations/new") }
        case .failed(let error):
            defaults.set(Self.failureText(error, retrying: retrying), forKey: Self.lastFailureKey)
            githubStatus = connectedStatus()
        }
    }

    // MARK: Analytics

    /// Where this Mac stands, sent with every event and kept on the user profile (`AnalyticsEvent.petSettings`).
    nonisolated static func analyticsStatus(in defaults: UserDefaults) -> String {
        if defaults.string(forKey: loginKey) == nil { return "none" }
        if defaults.data(forKey: publishedKey) == nil || defaults.bool(forKey: offReadmeKey) { return "connected" }
        return defaults.object(forKey: autoPublishKey) as? Bool ?? true ? "published" : "paused"
    }

    private static func trigger(_ mode: PublishMode) -> String { mode == .automatic ? "automatic" : "manual" }

    private func recordConnectFailure(_ error: GitHubError?) {
        let reason = switch error {
        case .expired: "expired"
        case .denied: "denied"
        default: "network"
        }
        record(AnalyticsEvent(name: "github_pet_connect_failed", properties: ["connectFailure": .string(reason)]))
    }

    private func recordSetupNeed(_ need: String, mode: PublishMode) {
        record(AnalyticsEvent(name: "github_pet_setup_needed", properties: ["setupNeed": .string(need), "trigger": .string(Self.trigger(mode))]))
    }

    private func recordPublishFailure(_ error: GitHubError, trigger: String) {
        var properties: [String: AnalyticsEvent.Value] = ["trigger": .string(trigger)]
        switch error {
        case .forbidden: properties["publishFailure"] = .string("forbidden")
        case .conflict: properties["publishFailure"] = .string("conflict")
        case .http(let status):
            properties["publishFailure"] = .string("http")
            properties["httpStatus"] = .int(status)
        default: properties["publishFailure"] = .string("network")
        }
        record(AnalyticsEvent(name: "github_pet_publish_failed", properties: properties))
    }

    private func recordRemovalFailure(_ outcome: PublishOutcome) {
        if case .failed(let error) = outcome { recordPublishFailure(error, trigger: "remove") }
    }

    private func recordRemoval(from place: String) {
        record(AnalyticsEvent(name: "github_pet_removed", properties: ["removedFrom": .string(place)]))
    }

    private func recordDisconnect(_ reason: String, petRemoved: Bool) {
        record(AnalyticsEvent(name: "github_pet_disconnected",
                              properties: ["disconnectReason": .string(reason), "petRemoved": .bool(petRemoved)]))
    }

    private func recordAutoPublish(_ on: Bool, reason: String) {
        record(AnalyticsEvent(name: "github_pet_auto_publish_changed", properties: ["enabled": .bool(on), "autoPublishReason": .string(reason)]))
    }

    private func returnedFromBrowser() { waitForSetup(checkNow: true) }

    private func open(_ address: String) {
        if let url = URL(string: address) { openURL(url) }
    }

    static func failureText(_ error: GitHubError, retrying: Bool) -> String {
        switch error {
        case .forbidden: L10n.t("저장소에 쓸 수 없어요. 브랜치 보호 설정을 확인해 주세요.")
        default: retrying ? L10n.t("반영하지 못했어요. 잠시 뒤 다시 해 볼게요.")
            : L10n.t("반영하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.")
        }
    }
}
